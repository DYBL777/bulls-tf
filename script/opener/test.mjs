// SPDX-License-Identifier: MIT
// Checks for the opener: the lock round is published strictly after picks close at every close
// time in a drand period, and a seal, lock and open round trip gives the pick and secret back
// and matches the seal. Needs the drand network. Run: node test.mjs
import { execFileSync } from "node:child_process";
import assert from "node:assert/strict";
import { mainnetClient, roundAt } from "tlock-js";
import { AbiCoder, keccak256 } from "ethers";
import { logReader, MIN_SPAN } from "./logs.mjs";

const info = await mainnetClient().chain().info();
const MARGIN = 60;
// Every remainder against the drand beat, and against the margin, over an hour of close times.
let checked = 0;
for (let unlock = 1_800_000_000; unlock < 1_800_003_600; unlock++) {
  const round = roundAt((unlock + MARGIN) * 1000, info) + 1;
  const publishedAt = info.genesis_time + (round - 1) * info.period;
  assert.ok(publishedAt > unlock + MARGIN, `round ${round} published at ${publishedAt} for a close at ${unlock}`);
  assert.ok(publishedAt <= unlock + MARGIN + info.period, "the first round after the margin, not a later one");
  checked++;
}
console.log(`lock round after the close: ${checked} close times`);

const buyer = "0x000000000000000000000000000000000000dEaD";
const unlock = Math.floor(Date.now() / 1000) - MARGIN - 2 * info.period; // already open
const out = execFileSync("node", ["lock.mjs", "seal", buyer, "345678", String(unlock)], { encoding: "utf8" }).trim().split("\n").pop();
const [seal, secret, locked, round] = out.split(" ");
assert.equal(Number(round), roundAt((unlock + MARGIN) * 1000, info) + 1, "seal uses the lock round");
const abi = AbiCoder.defaultAbiCoder();
assert.equal(seal, keccak256(abi.encode(["address", "uint256", "bytes32"], [buyer, 345678n, secret])), "seal");
const opened = execFileSync("node", ["lock.mjs", "open", locked], { encoding: "utf8" }).trim().split("\n").pop();
assert.equal(opened, `345678 ${secret}`, "open gives the pick and secret back");
console.log("seal, lock and open round trip: ok");

// The log reader against a node that refuses more than 200 blocks a request, as Base Sepolia's
// public node does: every log is found, in order, and the window narrows to one the node accepts.
const LIMIT = 200, events = [];
for (let b = 1_000; b <= 20_000; b += 37) events.push({ blockNumber: b });
const inRange = (from, to) => events.filter((e) => e.blockNumber >= from && e.blockNumber <= to);
let calls = 0, turnedAway = 0;
const node = {
  async queryFilter(_filter, from, to) {
    calls++;
    // Turns the third request away for its rate, as a public node does: it is sent again.
    if (calls === 3 && !turnedAway++) throw new Error("25/second request limit reached");
    if (to - from + 1 > LIMIT) throw new Error(`eth_getLogs is limited to a ${LIMIT} range`);
    return inRange(from, to);
  },
};
const reader = logReader(node, 2000, 0);
const got = await reader.between({}, 5_000, 9_000);
const nums = (list) => list.map((e) => e.blockNumber);
assert.deepEqual(nums(got), nums(inRange(5_000, 9_000)), "every log, in order");
assert.ok(reader.span() <= LIMIT && reader.span() >= MIN_SPAN, "a window the node accepts");
assert.equal(turnedAway, 1, "a request turned away for its rate was sent again");
const latest = await reader.latest({}, 12_345);
assert.equal(latest.blockNumber, inRange(0, 12_345).pop().blockNumber, "the latest at or before");
assert.equal(await reader.latest({}, 999), null, "none before the first");
const refusing = logReader({ async queryFilter() { throw new Error("down"); } }, 2000, 0);
await assert.rejects(refusing.between({}, 0, 10), /down/, "refused at every width: an error");
console.log(`log reader: ${got.length} logs found through a ${LIMIT}-block limit in ${calls} requests`);
