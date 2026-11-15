// SPDX-License-Identifier: MIT
import { describe, expect } from 'bun:test'
import { TxStatus } from '@chainlink/cre-sdk'
import { addContractMock, EvmMock, newTestRuntime, test } from '@chainlink/cre-sdk/test'
import { type Address, bytesToHex, decodeAbiParameters, parseAbi, parseAbiParameters } from 'viem'
import { Action, configSchema, findRound, GALLOP_STEPS, initWorkflow, onCronTrigger, type Config } from './workflow'

// ethereum-testnet-sepolia-base-1
const CHAIN_SELECTOR = 10344971235874465080n
const RECEIVER = '0x1111111111111111111111111111111111111111' as Address
const GAME = '0x2222222222222222222222222222222222222222' as Address
const FEED = '0x3333333333333333333333333333333333333333' as Address

const receiverAbi = parseAbi([
	'function nextAction() view returns (uint8 action, uint256 slot, bool needsRound, address game, address feed)',
	'function creditDue() view returns (bool)',
])
// settleDraw changes state on chain; it is declared view here only because the SDK's contract
// mock answers view calls. The selector, and so the call the workflow makes, is the same.
const gameAbi = parseAbi(['function settleDraw(uint80 roundId) view'])
const feedAbi = parseAbi([
	'function latestRoundData() view returns (uint80 roundId, int256 answer, uint256 startedAt, uint256 updatedAt, uint80 answeredInRound)',
	'function getRoundData(uint80 roundId) view returns (uint80 roundId, int256 answer, uint256 startedAt, uint256 updatedAt, uint80 answeredInRound)',
])

const config: Config = {
	schedule: '0 */3 * * * *',
	chainSelectorName: 'ethereum-testnet-sepolia-base-1',
	isTestnet: true,
	chainId: 84532,
	receiverAddress: RECEIVER,
	gasLimit: { settle: '8000000', continue: '8000000', credit: '6000000' },
}

const PHASE = 1n << 64n
const T0 = 1_700_000_000n
const CADENCE = 600n // a round every ten minutes

/** A feed phase of `n` rounds, aggregator rounds 1..n, round k published at T0 + k * CADENCE. */
function makeFeed(n: number) {
	const times = new Map<bigint, bigint>()
	for (let k = 1; k <= n; k++) times.set(PHASE + BigInt(k), T0 + BigInt(k) * CADENCE)
	return { n, times, firstId: PHASE + 1n, latestId: PHASE + BigInt(n) }
}

interface Setup {
	action: number
	slot: bigint
	needsRound: boolean
	feed: ReturnType<typeof makeFeed>
	creditDue?: boolean
	/** When set, the game refuses a settle with this reason. */
	refuse?: string
	reads: { count: number; feed: number; trials: bigint[] }
	writes: { gasLimit: string; payload: Hex }[]
	writeReply?: () => unknown
}
type Hex = `0x${string}`

function setup(s: Omit<Setup, 'reads' | 'writes'> & { writeReply?: Setup['writeReply'] }) {
	const evm = EvmMock.testInstance(CHAIN_SELECTOR)
	const reads = { count: 0, feed: 0, trials: [] as bigint[] }
	const writes: Setup['writes'] = []

	const receiver = addContractMock(evm, { address: RECEIVER, abi: receiverAbi })
	receiver.nextAction = () => {
		reads.count++
		return [s.action, s.slot, s.needsRound, GAME, FEED]
	}
	receiver.creditDue = () => {
		reads.count++
		return s.creditDue ?? false
	}
	receiver.writeReport = (input) => {
		const raw = input.report.rawReport as Uint8Array
		writes.push({ gasLimit: String(input.gasConfig.gasLimit), payload: bytesToHex(raw.slice(raw.length - 96)) })
		return (s.writeReply?.() ?? { txStatus: TxStatus.SUCCESS, txHash: new Uint8Array(32).fill(7) }) as never
	}

	const game = addContractMock(evm, { address: GAME, abi: gameAbi })
	game.settleDraw = (round) => {
		reads.count++
		reads.trials.push(round as bigint)
		if (s.refuse) throw new Error(s.refuse)
	}

	const feed = addContractMock(evm, { address: FEED, abi: feedAbi })
	feed.latestRoundData = () => {
		reads.count++
		reads.feed++
		const t = s.feed.times.get(s.feed.latestId) ?? 0n
		return [s.feed.latestId, 3000n * 10n ** 8n, t, t, s.feed.latestId]
	}
	feed.getRoundData = (id) => {
		reads.count++
		reads.feed++
		const t = s.feed.times.get(id as bigint)
		// A round that does not exist reverts on a real feed.
		if (t === undefined) throw new Error('No data present')
		return [id, 3000n * 10n ** 8n, t, t, id]
	}

	const runtime = newTestRuntime()
	;(runtime as unknown as { config: Config }).config = config
	return { runtime, reads, writes }
}

function decode(payload: Hex) {
	const [chainId, action, arg] = decodeAbiParameters(parseAbiParameters('uint256 chainId, uint8 action, uint256 arg'), payload)
	return { chainId, action, arg }
}

describe('what is due', () => {
	test('does nothing when nothing is due', () => {
		const { runtime, writes } = setup({ action: Action.NONE, slot: 0n, needsRound: false, feed: makeFeed(5) })
		expect(onCronTrigger(runtime as never)).toBe('Idle')
		expect(writes.length).toBe(0)
	})

	test('sends a continue report with the chain id and no round', () => {
		const { runtime, writes } = setup({ action: Action.CONTINUE, slot: 0n, needsRound: false, feed: makeFeed(5) })
		expect(onCronTrigger(runtime as never)).toContain('Sent continue')
		expect(writes.length).toBe(1)
		expect(decode(writes[0].payload)).toEqual({ chainId: 84532n, action: Action.CONTINUE, arg: 0n })
		expect(writes[0].gasLimit).toBe('8000000')
	})

	test('sends a credit report with its own gas limit', () => {
		const { runtime, writes } = setup({ action: Action.CREDIT, slot: 0n, needsRound: false, feed: makeFeed(5) })
		expect(onCronTrigger(runtime as never)).toContain('Sent credit')
		expect(decode(writes[0].payload).action).toBe(Action.CREDIT)
		expect(writes[0].gasLimit).toBe('6000000')
	})

	test('settles a draw under the minimum field with round 0 and reads no feed', () => {
		const { runtime, writes, reads } = setup({ action: Action.SETTLE, slot: T0, needsRound: false, feed: makeFeed(5) })
		expect(onCronTrigger(runtime as never)).toContain('Sent settle')
		expect(decode(writes[0].payload)).toEqual({ chainId: 84532n, action: Action.SETTLE, arg: 0n })
		expect(reads.feed).toBe(0)
		expect(reads.trials).toEqual([0n])
	})

	test('settles on the first round at or after the slot', () => {
		const feed = makeFeed(40)
		// The slot falls between rounds 38 and 39: round 39 is the first at or after it.
		const slot = T0 + 38n * CADENCE + 1n
		const { runtime, writes, reads } = setup({ action: Action.SETTLE, slot, needsRound: true, feed })
		expect(onCronTrigger(runtime as never)).toContain('on round')
		expect(decode(writes[0].payload).arg).toBe(PHASE + 39n)
		expect(writes[0].gasLimit).toBe('8000000')
		// The settle was tried first, on the same round.
		expect(reads.trials).toEqual([PHASE + 39n])
	})
})

describe('trying the settle first', () => {
	test('a settle the game refuses sends nothing when nothing is due to credit', () => {
		const r = setup({ action: Action.SETTLE, slot: T0 + 8n * CADENCE + 1n, needsRound: true, feed: makeFeed(10), refuse: 'execution reverted: StalePrice()' })
		const out = onCronTrigger(r.runtime as never)
		expect(out).toContain('Waiting: the game refuses the settle now (execution reverted: StalePrice())')
		expect(r.writes.length).toBe(0)
	})

	test('a settle the game refuses credits earlier winners instead when any are due', () => {
		const r = setup({ action: Action.SETTLE, slot: T0 + 8n * CADENCE + 1n, needsRound: true, feed: makeFeed(10), refuse: 'execution reverted: SequencerDown()', creditDue: true })
		const out = onCronTrigger(r.runtime as never)
		expect(out).toContain('Sent credit (settle waiting: the game refuses the settle now (execution reverted: SequencerDown()))')
		expect(r.writes.length).toBe(1)
		expect(decode(r.writes[0].payload)).toEqual({ chainId: 84532n, action: Action.CREDIT, arg: 0n })
		expect(r.writes[0].gasLimit).toBe('6000000')
	})

	test('a refused draw under the minimum field is tried on round 0 and waits too', () => {
		const r = setup({ action: Action.SETTLE, slot: T0, needsRound: false, feed: makeFeed(5), refuse: 'execution reverted: TooEarly()' })
		expect(onCronTrigger(r.runtime as never)).toContain('Waiting: the game refuses the settle now (execution reverted: TooEarly())')
		expect(r.reads.trials).toEqual([0n])
		expect(r.writes.length).toBe(0)
	})

	test('only a revert counts as a refusal: out of gas or any other failure sends the settle', () => {
		for (const msg of ['out of gas', 'gas required exceeds allowance (2000000)', 'connection reset by peer', '']) {
			const r = setup({ action: Action.SETTLE, slot: T0 + 8n * CADENCE + 1n, needsRound: true, feed: makeFeed(10), refuse: msg || ' ' })
			expect(onCronTrigger(r.runtime as never)).toContain(`Sent settle on round ${PHASE + 9n}`)
			expect(decode(r.writes[0].payload)).toEqual({ chainId: 84532n, action: Action.SETTLE, arg: PHASE + 9n })
			expect(r.runtime.getLogs().join('\n')).toContain('failed without a revert; sending the settle anyway')
		}
	})

	test("the trial's full message is logged, not cut short", () => {
		const long = `execution reverted: ${'x'.repeat(300)}`
		const r = setup({ action: Action.SETTLE, slot: T0 + 8n * CADENCE + 1n, needsRound: true, feed: makeFeed(10), refuse: long })
		const out = onCronTrigger(r.runtime as never)
		expect(out).toContain('...')
		expect(out.length).toBeLessThan(long.length)
		expect(r.runtime.getLogs().join('\n')).toContain(long)
	})

	test('the longest run (full search, refused trial, credit read) stays inside 14 reads (CRE allows 15)', () => {
		let most = 0
		for (const n of [16, 17, 20, 31, 40, 64]) {
			for (let back = 0; back < Math.min(n, 2 ** (GALLOP_STEPS - 1)); back++) {
				const slot = T0 + BigInt(n - back) * CADENCE
				const r = setup({ action: Action.SETTLE, slot, needsRound: true, feed: makeFeed(n), refuse: 'execution reverted: StalePrice()', creditDue: true })
				expect(onCronTrigger(r.runtime as never)).toContain('Sent credit (settle waiting: the game refuses')
				most = Math.max(most, r.reads.count)
			}
		}
		expect(most).toBe(14)
	})
})

describe('finding the round', () => {
	/** The oracle: the first round whose time is at or after the slot. */
	function firstAtOrAfter(feed: ReturnType<typeof makeFeed>, slot: bigint): bigint | null {
		for (let k = 1; k <= feed.n; k++) {
			const id = PHASE + BigInt(k)
			if ((feed.times.get(id) as bigint) >= slot) return id
		}
		return null
	}

	function search(n: number, slot: bigint) {
		const feed = makeFeed(n)
		const { runtime, reads } = setup({ action: Action.SETTLE, slot, needsRound: true, feed })
		const evm = EvmMock.testInstance(CHAIN_SELECTOR)
		void evm
		return { feed, runtime, reads }
	}

	test('matches a brute-force search wherever it can reach, and with the trial run stays inside 13 reads (CRE allows 15)', () => {
		const reach = 2 ** (GALLOP_STEPS - 1) // an answer must be fewer rounds back than this
		let checked = 0
		for (const n of [1, 2, 3, 5, 16, 31, 32, 33, 40, 64, 100]) {
			for (let back = 0; back < n; back++) {
				// A slot just after round (n - back - 1), so the answer is `back` rounds below the latest;
				// and one exactly on a round's time.
				for (const offset of [1n, 0n]) {
					const target = n - back
					const slot = T0 + BigInt(target) * CADENCE + (offset === 0n ? 0n : -CADENCE + offset)
					const feed = makeFeed(n)
					const expected = firstAtOrAfter(feed, slot)
					const { runtime, reads } = setup({ action: Action.SETTLE, slot, needsRound: true, feed })
					const out = onCronTrigger(runtime as never)
					expect(reads.count).toBeLessThanOrEqual(13)
					const distance = Number(feed.latestId - (expected as bigint))
					if (distance < reach) {
						expect(out).toContain(`on round ${expected}`)
					} else {
						expect(out).toContain('further back than the search reaches')
					}
					checked++
				}
			}
		}
		expect(checked).toBeGreaterThan(400)
	})

	test('waits when the feed has nothing at or after the slot yet', () => {
		const feed = makeFeed(10)
		const { runtime, writes } = setup({ action: Action.SETTLE, slot: T0 + 11n * CADENCE, needsRound: true, feed })
		expect(onCronTrigger(runtime as never)).toContain('no round at or after the slot yet')
		expect(writes.length).toBe(0)
	})

	test('while a settle waits, credits earlier winners if any are due, inside 15 reads', () => {
		// The feed has nothing at or after the slot yet.
		let r = setup({ action: Action.SETTLE, slot: T0 + 11n * CADENCE, needsRound: true, feed: makeFeed(10), creditDue: true })
		let out = onCronTrigger(r.runtime as never)
		expect(out).toContain('Sent credit (settle waiting: the feed has no round at or after the slot yet)')
		expect(r.writes.length).toBe(1)
		expect(decode(r.writes[0].payload)).toEqual({ chainId: 84532n, action: Action.CREDIT, arg: 0n })
		expect(r.writes[0].gasLimit).toBe('6000000')
		// The slot is further back than the search reaches: the longest run that credits instead.
		r = setup({ action: Action.SETTLE, slot: T0 + 28n * CADENCE, needsRound: true, feed: makeFeed(60), creditDue: true })
		out = onCronTrigger(r.runtime as never)
		expect(out).toContain('settle waiting: the slot is further back than the search reaches')
		expect(decode(r.writes[0].payload).action).toBe(Action.CREDIT)
		expect(r.reads.count).toBe(9)
		expect(r.reads.count).toBeLessThanOrEqual(15)
	})

	test('while a settle waits with nothing to credit, sends nothing', () => {
		const r = setup({ action: Action.SETTLE, slot: T0 + 28n * CADENCE, needsRound: true, feed: makeFeed(60), creditDue: false })
		expect(onCronTrigger(r.runtime as never)).toContain('Waiting: the slot is further back')
		expect(r.writes.length).toBe(0)
	})

	test('names the first round of a phase when the slot predates every round in it', () => {
		const feed = makeFeed(3)
		const { runtime, writes } = setup({ action: Action.SETTLE, slot: T0, needsRound: true, feed })
		expect(onCronTrigger(runtime as never)).toContain('on round')
		expect(decode(writes[0].payload).arg).toBe(PHASE + 1n)
	})

	test('a slot exactly on a round takes that round', () => {
		const feed = makeFeed(20)
		const slot = T0 + 12n * CADENCE
		const { runtime, writes } = setup({ action: Action.SETTLE, slot, needsRound: true, feed })
		onCronTrigger(runtime as never)
		expect(decode(writes[0].payload).arg).toBe(PHASE + 12n)
	})

	test('the search reaches 31 rounds back and no further', () => {
		const feed = makeFeed(60)
		// Answer 31 back from the latest (round 29): reachable.
		let slot = T0 + 29n * CADENCE
		let r = setup({ action: Action.SETTLE, slot, needsRound: true, feed })
		expect(onCronTrigger(r.runtime as never)).toContain(`on round ${PHASE + 29n}`)
		// Answer 32 back (round 28): not reachable in one run.
		slot = T0 + 28n * CADENCE
		r = setup({ action: Action.SETTLE, slot, needsRound: true, feed })
		expect(onCronTrigger(r.runtime as never)).toContain('further back than the search reaches')
	})
})

describe('when a report fails', () => {
	test('a transaction that reverts is an error', () => {
		const { runtime } = setup({
			action: Action.CONTINUE, slot: 0n, needsRound: false, feed: makeFeed(2),
			writeReply: () => ({ txStatus: TxStatus.REVERTED, errorMessage: 'boom' }),
		})
		expect(() => onCronTrigger(runtime as never)).toThrow('failed')
	})

	test('a receiver that reverts (the game refused the call) is an error', () => {
		const { runtime } = setup({
			action: Action.CONTINUE, slot: 0n, needsRound: false, feed: makeFeed(2),
			writeReply: () => ({ txStatus: TxStatus.SUCCESS, receiverContractExecutionStatus: 1, txHash: new Uint8Array(32) }),
		})
		expect(() => onCronTrigger(runtime as never)).toThrow('receiver reverted')
	})

	test("a reply without the receiver's status is logged as not reported, not as done", () => {
		let r = setup({ action: Action.CONTINUE, slot: 0n, needsRound: false, feed: makeFeed(2) })
		expect(onCronTrigger(r.runtime as never)).toContain("Sent continue (the network did not report the receiver's outcome)")
		r = setup({
			action: Action.CONTINUE, slot: 0n, needsRound: false, feed: makeFeed(2),
			writeReply: () => ({ txStatus: TxStatus.SUCCESS, receiverContractExecutionStatus: 0, txHash: new Uint8Array(32) }),
		})
		const out = onCronTrigger(r.runtime as never)
		expect(out).toContain('Sent continue:')
		expect(out).not.toContain('did not report')
	})
})

describe('wiring', () => {
	test('one cron handler on the configured schedule', () => {
		expect(initWorkflow(config).length).toBe(1)
	})

	async function shipped() {
		return (await Bun.file(new URL('./config.staging.json', import.meta.url).pathname).json()) as Record<string, unknown>
	}

	test('the shipped staging config is refused until the receiver is filled in, and only for that', async () => {
		const raw = await shipped()
		const out = configSchema.safeParse(raw)
		expect(out.success).toBe(false)
		if (!out.success) {
			expect(out.error.issues.map((i) => i.path.join('.'))).toEqual(['receiverAddress'])
			expect(out.error.issues[0].message).toContain('zero placeholder')
		}
		const parsed = configSchema.parse({ ...raw, receiverAddress: RECEIVER })
		expect(parsed.chainId).toBe(84532)
		expect(parsed.chainSelectorName).toBe('ethereum-testnet-sepolia-base-1')
	})

	test('a gas limit of zero, over the CRE quota, or not a whole number is refused', async () => {
		const raw: Record<string, unknown> = { ...(await shipped()), receiverAddress: RECEIVER }
		for (const bad of ['0', '10000001', '8e6', '-1', '']) {
			const out = configSchema.safeParse({ ...raw, gasLimit: { ...(raw.gasLimit as object), settle: bad } })
			expect(out.success).toBe(false)
		}
		expect(configSchema.safeParse({ ...raw, gasLimit: { ...(raw.gasLimit as object), settle: '10000000' } }).success).toBe(true)
	})

	test('a receiver that is not an address is refused', async () => {
		const raw = await shipped()
		for (const bad of ['0x1234', 'receiver', '0x' + 'g'.repeat(40)]) {
			expect(configSchema.safeParse({ ...raw, receiverAddress: bad }).success).toBe(false)
		}
	})
})
