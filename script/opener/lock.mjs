// SPDX-License-Identifier: MIT
// Sealed picks for BullsTF 0.5.0: makes a seal and its drand time lock, and opens a lock.
//   node lock.mjs seal <buyer> <prediction> <unlockUnixTime> [margin] -> seal secret lockedHex round
//   node lock.mjs open <lockedHex>                                    -> prediction secret
// The lock is a drand quicknet time-lock (tlock) of abi.encode(uint256 prediction, bytes32 secret),
// armored, then hex-encoded as the `locked` bytes. It is locked to the first drand round published
// strictly after the unlock time (picks close) plus `margin` seconds (MARGIN, 60, if not given), so
// the key is not public while buys still land as long as the chain's clock is within the margin of
// real time, and anyone can open the ticket once it is, without the buyer. drand keeps real time
// and buys close on the chain's clock: after a sequencer stall the chain's clock can trail real time
// by more than the margin (KNOWN_ISSUES 9). A wider margin covers a longer lag and leaves the keeper
// less of the time between picks closing and the opening wait running out. Every ticket needs a
// fresh random secret (randomBytes below): a reused or guessable one lets anyone find the pick.
//   node lock.mjs round <unlockUnixTime> [margin]                     -> round publishTime  (a check)
import { timelockEncrypt, timelockDecrypt, roundAt, mainnetClient, Buffer } from "tlock-js";
import { AbiCoder, keccak256, hexlify, randomBytes, toUtf8Bytes, toUtf8String, getAddress } from "ethers";

const abi = AbiCoder.defaultAbiCoder();
const client = mainnetClient(); // drand quicknet, the chain tlock-js targets by default

const MARGIN = 60;
// The first round published strictly after `unlock + margin`: round r is published at
// genesis + (r - 1) * period, and roundAt gives the round already published at a time.
async function lockRound(unlock, margin = MARGIN) {
  if (!Number.isInteger(margin) || margin < 0) throw new Error("margin is whole seconds, 0 or more");
  const info = await client.chain().info();
  const round = roundAt((unlock + margin) * 1000, info) + 1;
  const publishedAt = info.genesis_time + (round - 1) * info.period;
  if (publishedAt <= unlock) throw new Error("lock round is not after the unlock time");
  return { round, publishedAt };
}

const [cmd, ...a] = process.argv.slice(2);
if (cmd === "round") {
  const { round, publishedAt } = await lockRound(Number(a[0]), a[1] === undefined ? MARGIN : Number(a[1]));
  console.log(round, publishedAt);
} else if (cmd === "seal") {
  const buyer = getAddress(a[0]);
  const prediction = BigInt(a[1]);
  const unlock = Number(a[2]);
  const secret = hexlify(randomBytes(32));
  const seal = keccak256(abi.encode(["address", "uint256", "bytes32"], [buyer, prediction, secret]));
  const { round } = await lockRound(unlock, a[3] === undefined ? MARGIN : Number(a[3]));
  const payload = Buffer.from(abi.encode(["uint256", "bytes32"], [prediction, secret]).slice(2), "hex");
  const armored = await timelockEncrypt(round, payload, client);
  console.log(seal, secret, hexlify(toUtf8Bytes(armored)), round);
} else if (cmd === "open") {
  const armored = toUtf8String(a[0]);
  const plain = await timelockDecrypt(armored, client);
  const [prediction, secret] = abi.decode(["uint256", "bytes32"], "0x" + Buffer.from(plain).toString("hex"));
  console.log(prediction.toString(), secret);
} else {
  console.error("usage: seal <buyer> <prediction> <unlockUnixTime> [margin] | open <lockedHex> | round <unlockUnixTime> [margin]");
  process.exit(2);
}
