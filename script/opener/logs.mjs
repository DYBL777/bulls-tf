// SPDX-License-Identifier: MIT
// Reads a contract's event logs a window of blocks at a time. Some public nodes refuse a wide
// range (Base Sepolia's own node allows 200 blocks); a refused window is halved, down to MIN_SPAN,
// and read again, and the narrower window is kept for the reads after it. Requests are spaced
// PACE_MS apart, and a request the node turns away for its request rate is sent again after a pause
// rather than taken as a refused range.
import { JsonRpcProvider } from "ethers";

export const MIN_SPAN = 50;
export const PACE_MS = 60;
export const RATE = /request limit|rate limit|too many requests|429/i;
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

// A provider for a public node that limits its request rate (Base Sepolia's own node: 25 a
// second): one request at a time, spaced PACE_MS apart, and a request turned away for its rate
// sent again after a pause, up to six times. The network is read once, not checked on every call.
export function pacedProvider(url, pace = PACE_MS) {
  let last = 0;
  class Paced extends JsonRpcProvider {
    async _send(payload) {
      for (let tries = 0; ; tries++) {
        const wait = last + pace - Date.now();
        if (wait > 0) await sleep(wait);
        last = Date.now();
        let res;
        try {
          res = await super._send(payload);
        } catch (err) {
          if (tries < 6 && RATE.test(String(err?.message ?? err))) { await sleep(1000 * (tries + 1)); continue; }
          throw err;
        }
        const limited = res.some((r) => r.error && RATE.test(String(r.error.message)));
        if (limited && tries < 6) { await sleep(1000 * (tries + 1)); continue; }
        return res;
      }
    }
  }
  return new Paced(url, undefined, { staticNetwork: true, batchMaxCount: 1 });
}

export function logReader(contract, span = 2000, pace = PACE_MS) {
  let s = span;
  let last = 0;
  // One request for the window, paced, with up to five tries when turned away for the rate.
  const read = async (filter, from, to) => {
    for (let tries = 0; ; tries++) {
      const wait = last + pace - Date.now();
      if (wait > 0) await sleep(wait);
      last = Date.now();
      try {
        return await contract.queryFilter(filter, from, to);
      } catch (err) {
        if (tries < 5 && RATE.test(String(err?.error?.message ?? err?.message ?? err))) {
          await sleep(1000 * (tries + 1));
          continue;
        }
        throw err;
      }
    }
  };
  const narrow = (err) => {
    if (s <= MIN_SPAN) throw err;
    s = Math.max(MIN_SPAN, Math.floor(s / 2));
  };
  return {
    span: () => s,
    // Every log matching `filter` from block `from` to block `to`, in block order.
    async between(filter, from, to) {
      const out = [];
      for (let b = from; b <= to; ) {
        const end = Math.min(to, b + s - 1);
        try {
          out.push(...(await read(filter, b, end)));
          b = end + 1;
        } catch (err) {
          narrow(err);
        }
      }
      return out;
    },
    // The latest log matching `filter` at or before block `to`, reading back to block `floor`;
    // null if there is none.
    async latest(filter, to, floor = 0) {
      for (let end = to; end >= floor; ) {
        const from = Math.max(floor, end - s + 1);
        let got;
        try {
          got = await read(filter, from, end);
        } catch (err) {
          narrow(err);
          continue;
        }
        if (got.length) return got[got.length - 1];
        end = from - 1;
      }
      return null;
    },
  };
}
