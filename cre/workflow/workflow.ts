// SPDX-License-Identifier: MIT
import {
	bytesToHex,
	cre,
	encodeCallMsg,
	getNetwork,
	prepareReportRequest,
	TxStatus,
	type Runtime,
} from '@chainlink/cre-sdk'
import {
	type Abi,
	type Address,
	type Hex,
	decodeFunctionResult,
	encodeAbiParameters,
	encodeFunctionData,
	parseAbi,
	parseAbiParameters,
	zeroAddress,
} from 'viem'
import { z } from 'zod'

// ─── Config ─────────────────────────────────────────────────
export const configSchema = z.object({
	/** Cron expression, five fields or six with seconds. CRE's minimum interval is 30 seconds. */
	schedule: z.string(),
	/** CRE's name for the chain, e.g. ethereum-testnet-sepolia-base-1 for Base Sepolia. */
	chainSelectorName: z.string(),
	isTestnet: z.boolean(),
	/** The chain id the receiver checks every report against (84532 for Base Sepolia). */
	chainId: z.number().int().positive(),
	/** The BullsKeeperReceiver this workflow sends reports to. */
	receiverAddress: z.string(),
	/** Gas limit per kind of report, as decimal strings. CRE allows at most 10,000,000. */
	gasLimit: z.object({
		settle: z.string(),
		continue: z.string(),
		credit: z.string(),
	}),
})
export type Config = z.infer<typeof configSchema>

// ─── What the workflow reads ────────────────────────────────
const receiverAbi = parseAbi([
	'function GAME() view returns (address)',
	'function nextAction() view returns (uint8 action, uint256 slot, bool needsRound)',
	'function creditDue() view returns (bool)',
])
const gameAbi = parseAbi(['function PRICE_FEED() view returns (address)'])
const feedAbi = parseAbi([
	'function latestRoundData() view returns (uint80 roundId, int256 answer, uint256 startedAt, uint256 updatedAt, uint80 answeredInRound)',
	'function getRoundData(uint80 roundId) view returns (uint80 roundId, int256 answer, uint256 startedAt, uint256 updatedAt, uint80 answeredInRound)',
])

/** The receiver's Action enum. */
export const Action = { NONE: 0, SETTLE: 1, CONTINUE: 2, CREDIT: 3 } as const

/**
 * CRE allows 15 chain reads in one run. A settlement uses 4 before the search (the next action,
 * the game, its feed, the latest round). The search then takes six doubling steps back from the
 * latest round (1, 2, 4, 8, 16, 32, reaching a round 31 back) and bisects the span they leave (at
 * most four more): 14 reads in all. A run that cannot name a round makes one more read (whether a
 * credit is due) after a search that stopped short: 11 at most.
 * Quotas: https://docs.chain.link/cre/service-quotas
 */
export const GALLOP_STEPS = 6

type EvmClient = InstanceType<typeof cre.capabilities.EVMClient>

function read(
	runtime: Runtime<Config>,
	client: EvmClient,
	to: Address,
	abi: Abi,
	functionName: string,
	args: readonly unknown[] = [],
): unknown {
	const data = encodeFunctionData({ abi, functionName, args })
	const reply = client
		.callContract(runtime, { call: encodeCallMsg({ from: zeroAddress, to, data }) })
		.result()
	return decodeFunctionResult({ abi, functionName, data: bytesToHex(reply.data) })
}

/** What a feed says about a round: its time, or null if the round does not exist. */
function roundTime(runtime: Runtime<Config>, client: EvmClient, feed: Address, id: bigint): bigint | null {
	try {
		const r = read(runtime, client, feed, feedAbi, 'getRoundData', [id]) as readonly [bigint, bigint, bigint, bigint, bigint]
		// A round that does not exist reverts on a real feed; one that reads as zeros is treated alike.
		return r[3] === 0n ? null : r[3]
	} catch {
		return null
	}
}

/**
 * The first round of `feed` published at or after `slot`, or why there is none to name yet.
 *
 * Starts at the latest round, doubles its way back until it finds a round that predates the slot
 * (or does not exist, as below the first round of a feed's current phase), then bisects. The
 * game accepts only the first round at or after the slot, so the answer is the round just above
 * the one that predates it. Round ids in one phase are consecutive, so stepping back is a
 * subtraction. If the slot is further back than the doubling reaches, it says so and the keeper
 * script does it by hand.
 */
export function findRound(
	runtime: Runtime<Config>,
	client: EvmClient,
	feed: Address,
	slot: bigint,
): { round: bigint } | { wait: string } {
	const latest = read(runtime, client, feed, feedAbi, 'latestRoundData') as readonly [bigint, bigint, bigint, bigint, bigint]
	const latestId = latest[0]
	if (latest[3] < slot) return { wait: 'the feed has no round at or after the slot yet' }

	// `hi` is a distance back from the latest round known to be at or after the slot; `lo`, one
	// known to predate it.
	let hi = 0n
	let lo = -1n
	let step = 1n
	for (let i = 0; i < GALLOP_STEPS; i++) {
		const t = roundTime(runtime, client, feed, latestId - step)
		if (t === null || t < slot) {
			lo = step
			break
		}
		hi = step
		step *= 2n
	}
	if (lo < 0n) return { wait: 'the slot is further back than the search reaches; settle by hand' }

	while (lo - hi > 1n) {
		const mid = (lo + hi) / 2n
		const t = roundTime(runtime, client, feed, latestId - mid)
		if (t === null || t < slot) lo = mid
		else hi = mid
	}
	return { round: latestId - hi }
}

// ─── One run ────────────────────────────────────────────────
export const onCronTrigger = (runtime: Runtime<Config>): string => {
	const cfg = runtime.config
	const network = getNetwork({
		chainFamily: 'evm',
		chainSelectorName: cfg.chainSelectorName,
		isTestnet: cfg.isTestnet,
	})
	if (!network) throw new Error(`Network not found: ${cfg.chainSelectorName}`)
	const client = new cre.capabilities.EVMClient(network.chainSelector.selector)
	const receiver = cfg.receiverAddress as Address

	const [due, slot, needsRound] = read(runtime, client, receiver, receiverAbi, 'nextAction') as readonly [number, bigint, boolean]
	if (due === Action.NONE) {
		runtime.log('Nothing due.')
		return 'Idle'
	}
	let action: number = due
	let waiting = ''

	let arg = 0n
	let gasLimit = cfg.gasLimit.continue
	if (action === Action.SETTLE) {
		gasLimit = cfg.gasLimit.settle
		if (needsRound) {
			const game = read(runtime, client, receiver, receiverAbi, 'GAME') as Address
			const feed = read(runtime, client, game, gameAbi, 'PRICE_FEED') as Address
			const found = findRound(runtime, client, feed, slot)
			if ('wait' in found) {
				// Winners of earlier draws need not wait for this one: credit them meanwhile.
				if (!(read(runtime, client, receiver, receiverAbi, 'creditDue') as boolean)) {
					runtime.log(`Settle waiting: ${found.wait}.`)
					return `Waiting: ${found.wait}`
				}
				action = Action.CREDIT
				waiting = ` (settle waiting: ${found.wait})`
			} else {
				arg = found.round
			}
		}
	}
	if (action === Action.CREDIT) {
		gasLimit = cfg.gasLimit.credit
	}

	const payload: Hex = encodeAbiParameters(parseAbiParameters('uint256 chainId, uint8 action, uint256 arg'), [
		BigInt(cfg.chainId),
		action,
		arg,
	])
	const report = runtime.report(prepareReportRequest(payload)).result()
	const result = client.writeReport(runtime, { receiver, report, gasConfig: { gasLimit } }).result()

	const name = ['none', 'settle', 'continue', 'credit'][action] ?? `action ${action}`
	if (result.txStatus !== TxStatus.SUCCESS) {
		throw new Error(`Report for ${name} failed: ${result.errorMessage || result.txStatus}`)
	}
	if (result.receiverContractExecutionStatus !== undefined && result.receiverContractExecutionStatus !== 0) {
		throw new Error(`The receiver reverted the ${name} report (the game refused the call): status ${result.receiverContractExecutionStatus}`)
	}
	const txHash = bytesToHex(result.txHash || new Uint8Array(32))
	const note = (action === Action.SETTLE && needsRound ? ` on round ${arg}` : '') + waiting
	runtime.log(`Sent ${name}${note}. tx ${txHash}`)
	return `Sent ${name}${note}: ${txHash}`
}

// ─── Wiring ─────────────────────────────────────────────────
export function initWorkflow(config: Config) {
	const cron = new cre.capabilities.CronCapability()
	return [cre.handler(cron.trigger({ schedule: config.schedule }), onCronTrigger)]
}
