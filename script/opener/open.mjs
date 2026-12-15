// SPDX-License-Identifier: MIT
// Keeper: opens every sealed ticket of the current draw from its drand lock, once picks have closed.
//   node open.mjs <rpc> <game> [fromBlock]     (signer key in env KEEPER_KEY, never printed)
// Finds the block the current epoch opened in (its EpochOpened event, read back from the head;
// `fromBlock`, if given, is used instead and must be at or before it), reads that epoch's
// TicketBought events from there in windows the node accepts (logs.mjs), skips tickets already
// open (pickOf != 0) or bought in the open, decrypts each `locked` payload (each round's beacon
// fetched once), checks it against the ticket's seal, and sends reveal for each batch of BATCH as
// soon as it is full, so the first tickets are open while the rest are still being decrypted. A
// draw whose paid field is under MIN_FIELD once picks have closed will be refunded, so it is not
// opened. Prints how many it opened and how many are left sealed: run it again until that is zero.
import { timelockDecrypt, mainnetClient, Buffer } from "tlock-js";
import { Wallet, Contract, AbiCoder, toUtf8String, keccak256 } from "ethers";
import { logReader, pacedProvider } from "./logs.mjs";

const BATCH = 100;
const [rpc, game, fromArg] = process.argv.slice(2);
const provider = pacedProvider(rpc);
const signer = new Wallet(process.env.KEEPER_KEY, provider);
const abi = [
  "function currentEpoch() view returns (uint256)",
  "function picksCloseAt() view returns (uint256)",
  "function phase() view returns (uint8)",
  "function pickOf(uint256) view returns (uint256)",
  "function MAX_PREDICTION() view returns (uint256)",
  "function MIN_FIELD() view returns (uint256)",
  "function freeTicketsIn(uint256) view returns (uint256)",
  "function epochInfo(uint256) view returns (uint256 draw, uint8 status, uint256 slot, uint256 ticketsSold, uint256 price, uint256[3] perHead)",
  "function reveal(uint256[] ids, uint256[] predictions, bytes32[] secrets)",
  "event EpochOpened(uint256 indexed epoch, uint256 indexed draw, uint256 slot)",
  "event TicketBought(uint256 indexed ticket, address indexed player, uint256 indexed epoch, bytes32 sealedPicks, uint256 prediction, uint256 price, bool fromWinnings, bytes locked)",
];
const g = new Contract(game, abi, signer);
const coder = AbiCoder.defaultAbiCoder();
const base = mainnetClient();
// One fetch per round: locks made by lock.mjs for one draw share a round, though a buyer may name
// any round.
const beacons = new Map();
const drand = {
  options: base.options,
  chain: () => base.chain(),
  latest: () => base.latest(),
  get: async (round) => {
    if (!beacons.has(round)) beacons.set(round, base.get(round));
    return beacons.get(round);
  },
};

// tlock-js logs every beacon it reads; kept out of the keeper's log.
async function quiet(f) {
  const log = console.log;
  console.log = () => {};
  try { return await f(); } finally { console.log = log; }
}

if (Number(await g.phase()) !== 1) { console.log("not open"); process.exit(0); }
const now = (await provider.getBlock("latest")).timestamp;
const close = Number(await g.picksCloseAt());
if (now < close) { console.log("picks still open until", close); process.exit(0); }
const ep = await g.currentEpoch();
const paid = (await g.epochInfo(ep)).ticketsSold - (await g.freeTicketsIn(ep));
const minField = await g.MIN_FIELD();
if (paid < minField) {
  console.log(`epoch ${ep}: ${paid} paid tickets, under the minimum field of ${minField}: it will be refunded, nothing opened`);
  process.exit(0);
}
const maxPrediction = await g.MAX_PREDICTION();
const head = await provider.getBlockNumber();
const reader = logReader(g);
let start = fromArg === undefined ? null : Number(fromArg);
if (start === null) {
  const opened = await reader.latest(g.filters.EpochOpened(ep), head);
  if (!opened) { console.log(`no EpochOpened event found for epoch ${ep}`); process.exit(1); }
  start = opened.blockNumber;
}
const logs = await reader.between(g.filters.TicketBought(null, null, ep), start, head);
let ids = [], preds = [], secrets = [];
let failed = 0, noLock = 0, opened = 0, gas = 0n;
// Sends what is queued as one reveal.
async function send() {
  if (ids.length === 0) return;
  const r = await (await g.reveal(ids, preds, secrets)).wait();
  opened += ids.length; gas += r.gasUsed;
  ids = []; preds = []; secrets = [];
}
for (const l of logs) {
  const [ticket, , , seal, , , , locked] = l.args;
  if (seal === "0x" + "0".repeat(64)) continue;          // bought in the open
  if ((await g.pickOf(ticket)) !== 0n) continue;          // already open
  if (locked === "0x") { noLock++; continue; }             // sealed with no lock: only its buyer can open it
  try {
    const plain = await quiet(() => timelockDecrypt(toUtf8String(locked), drand));
    const [p, s] = coder.decode(["uint256", "bytes32"], "0x" + Buffer.from(plain).toString("hex"));
    // reveal reverts the whole batch on one bad entry, so check each against its seal first: a
    // lock that does not match its seal (a mistake, or on purpose) is left sealed, not sent.
    const owner = l.args[1];
    if (p === 0n || p > maxPrediction || keccak256(coder.encode(["address", "uint256", "bytes32"], [owner, p, s])) !== seal) { failed++; continue; }
    ids.push(ticket); preds.push(p); secrets.push(s);
  } catch { failed++; continue; }
  if (ids.length === BATCH) await send();
}
await send();
const left = failed + noLock;
console.log(`epoch ${ep}: opened ${opened}, left sealed ${left} (${failed} did not open or did not match their seal, ${noLock} carry no lock), gas ${gas}`);
