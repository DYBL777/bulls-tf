// SPDX-License-Identifier: BUSL-1.1
// Licensed under the Business Source License 1.1.
// Change Date: 1 February 2030. On the Change Date, available under MIT.

pragma solidity 0.8.24;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {ReentrancyGuard} from "@openzeppelin/contracts/security/ReentrancyGuard.sol";
import {Ownable2Step} from "@openzeppelin/contracts/access/Ownable2Step.sol";
import {AggregatorV3Interface} from "@chainlink/contracts/src/v0.8/shared/interfaces/AggregatorV3Interface.sol";

import {SeasonArc} from "season-arc/SeasonArc.sol";

/// @notice The bounds a Chainlink aggregator reports. A proxy does not expose them itself, so they
///         are read from the aggregator behind it (see IAggregatorProxy and _readPinnedPrice).
interface IAggregatorBounds {
    function minAnswer() external view returns (int192);
    function maxAnswer() external view returns (int192);
}

/// @notice The aggregator a Chainlink proxy currently points at.
interface IAggregatorProxy {
    function aggregator() external view returns (address);
}

/**
 * @title  BullsTF
 * @notice A fixed-term price-prediction season on USDC. Players predict where a Chainlink price
 *         feed will settle at each draw's slot; the closest tickets share the draw's prize in
 *         three tiers.
 *
 *         ENTRY. A ticket carries one prediction, a whole number of PRICE_STEP feed units (one
 *         cent on the ETH deployment), from 1 to MAX_PREDICTION. Picks close PICK_CUTOFF before
 *         the slot.
 *
 *         SEALED PICKS. A pick is sealed when it is bought: the buyer posts keccak256(abi.encode(
 *         buyer, prediction, secret)), and the prediction and secret encrypted to a drand round
 *         after picks close, so a sealed pick is not readable from the chain while picks are open
 *         (a buyer may open its own earlier). Once picks close the drand key is public, and anyone
 *         (the keeper) opens every ticket with reveal(). Until every ticket is open, a draw cannot
 *         settle before REVEAL_GRACE past its slot, so the keeper has time to open them all. A
 *         ticket still sealed when settlement starts stays in the field and cannot win. A buy that
 *         passes a zero seal buys in the open at the wallet's last opened paid prediction. A pick
 *         cannot be changed once bought.
 *
 *         SETTLEMENT. Anyone may settle a draw once its slot has passed and every ticket is open,
 *         or REVEAL_GRACE has run past the slot, by naming the first feed round published at or
 *         after the slot; a draw in which no ticket was opened is cancelled instead. Within one
 *         phase of the feed's proxy only one round satisfies that, and an older phase's rounds
 *         count only until the next phase has published, so the settled price does not depend on
 *         who settles or when; a feed upgrade around the slot is the exception (KNOWN_ISSUES 6).
 *         That round is refused if its answer is at or beyond the minAnswer or maxAnswer of the
 *         aggregator behind the proxy, and no later round of the same phase can stand in for it,
 *         so the draw then waits for the stall close. A walk needing more than WALK_BUDGET units
 *         takes more than one call: continueSettle carries the work on, and anyone may call it.
 *
 *         WINNERS. Tickets rank by distance from the settled price. Between tickets with the
 *         same prediction, the one bought first ranks first. Between two predictions exactly
 *         the same distance away, one below the price and one above, the one below ranks first.
 *         The tier lines fall at T1_WIN_BPS, T1_WIN_BPS + T2_WIN_BPS and all three together of the
 *         paid field, each rounded down, with at least one winner in each tier: the tickets inside
 *         the first line win tier one, and so on. A ticket still sealed at settlement cannot win,
 *         so a tier can fill short (see SIZING). Each tier's pool is shared equally among its
 *         winners. Anyone may credit a ticket's prize with settleTickets; its owner withdraws
 *         with claimPrize.
 *
 *         SIZING. Each draw's prize is sized by SeasonArc, a linked library, from the pot, the
 *         draws remaining and the income just seen, aiming for prizes that rise across the
 *         season. Every draw except the last returns RESEED_BPS of what it sizes to the pot.
 *         The last draw is sized to the whole pot and returns nothing. A tier that fills short
 *         returns what it did not pay to the pot; in the last draw it is shared instead per ticket
 *         over every paid ticket of the season, the same claim as the stall close (ENDINGS), so
 *         the winners found keep their tier's prize and no lone opened ticket takes the pot.
 *
 *         MINIMUM FIELD. A draw with fewer than MIN_FIELD paid tickets, or with no opened ticket,
 *         does not run: its tickets are refunded in full and the same draw number reopens at the
 *         next slot.
 *
 *         ENDINGS. A season ends when its last draw resolves, and what rounding leaves in the
 *         pot is owed to the beneficiary; what the last draw's short tiers did not pay is shared
 *         per ticket among every paid ticket of the season (claimSweep). If no draw resolves for
 *         STALL_TIMEOUT, anyone may close the game (a draw holding MIN_FIELD tickets gets
 *         STALL_TIMEOUT after its own slot first): the open draw is refunded and what is left in
 *         the pot is shared the same way among every paid ticket of the draws that resolved.
 *
 *         THE WALK. Each ticket goes into a bucket for its prediction, and each bucket counts
 *         its tickets in buying order; a bitmap marks occupied buckets, and a summary bitmap
 *         marks occupied bitmap words. Settlement starts at the settled price and takes the
 *         nearer of the next occupied bucket below and above, placing the three tier lines as
 *         the running count crosses them, counting opened tickets only. Each line is recorded as
 *         a bucket and the highest ticket id inside the line in it (boundaries()), and a ticket's
 *         tier is read from the lines when it is credited. A scan over the draw's ticket ids,
 *         eight to a word, finds that id. The work per draw follows the occupied buckets inside
 *         the winning band and the empty range crossed, plus SCAN_WORD_UNITS for every eight
 *         tickets the scan reads, and a line the opened tickets never reach is recorded as ALL.
 */
contract BullsTF is ReentrancyGuard, Ownable2Step {
    using SafeERC20 for IERC20;

    // ── Errors ────────────────────────────────────────────────────────────────

    error WrongPhase();
    /// @notice Too soon: a first slot that leaves less than a full buying window and cutoff; a
    ///         settle before the draw's slot, or before REVEAL_GRACE past it while tickets are
    ///         still sealed; another wallet's ticket opened before picks close; or a stall close
    ///         before the stall timeout has run.
    error TooEarly();
    /// @notice Picks for the draw have closed, or the buy names an epoch that is not the open one.
    error PicksClosed();
    /// @notice Ticket sales have stopped: once a draw has resolved, none has completed for
    ///         BUY_HALT_AFTER. The game is still open to settlement and, later, to a stall close.
    error GameStalled();
    error FieldFull();
    error WalletLimit();
    /// @notice A zero seal from a wallet with no opened paid prediction to reuse, or a revealed
    ///         prediction of zero or above MAX_PREDICTION.
    error BadPrediction();
    /// @notice The round named is not the first valid feed round at or after the draw's slot;
    ///         or it opens a new feed phase and was published more than PINNED_ROUND_TOLERANCE
    ///         after the slot; or its answer is at or beyond the aggregator's bounds, or above
    ///         2**128 - 1.
    error BadRound();
    error SequencerNotReady();
    /// @notice A zero address; a token, feed, sequencer feed or SeasonArc link with no code; a
    ///         beneficiary that is the game, the token or the feed; or a zero treasury recipient.
    error InvalidAddress();
    /// @notice Not enough credited balance for the ticket, or a treasury withdrawal of zero or of
    ///         more than the released treasury.
    error InsufficientBalance();
    error NothingToClaim();
    error AlreadyClaimed();
    error DrawNotResolved();
    /// @notice An open draw holding at least MIN_FIELD tickets may be stall-closed only once
    ///         STALL_TIMEOUT has also run from its slot.
    error StillSettleable();
    error RenounceDisabled();
    /// @notice A constructor setting out of range, or a first slot more than 30 days out.
    error BadSetting();
    /// @notice The settlement scan reached the end of the draw's tickets with a tier line unplaced.
    ///         The books make this unreachable; it reverts rather than place a line wrongly.
    error ScanIncomplete();
    /// @notice A reveal's lists differ in length, a ticket is not in the open draw, or a
    ///         prediction and secret do not match the ticket's seal.
    error BadReveal();
    /// @notice A buy's `locked` or `freeLocked` is longer than MAX_LOCK_BYTES.
    error LockTooLong();

    // ── Events ────────────────────────────────────────────────────────────────

    event GameStarted(uint256 firstSlot);
    event EpochOpened(uint256 indexed epoch, uint256 indexed draw, uint256 slot);
    /// @notice A ticket bought, or a free ticket that came with it. `sealedPicks` is its seal and
    ///         `locked` the prediction and secret locked until picks close, or, with a zero seal,
    ///         the ticket's `prediction` is the wallet's last revealed one, in the open (zero
    ///         otherwise). `price` is what it cost (zero for a free ticket), and `fromWinnings`
    ///         whether the buyer's credited balance paid for it.
    event TicketBought(
        uint256 indexed ticket, address indexed player, uint256 indexed epoch, bytes32 sealedPicks,
        uint256 prediction, uint256 price, bool fromWinnings, bytes locked
    );
    /// @notice A sealed ticket opened: `prediction` matched its seal.
    event PicksRevealed(uint256 indexed ticket, uint256 prediction);
    /// @notice A draw under the minimum field, with no opened ticket, or sized to zero, refunded
    ///         in full: `refunded` is what its tickets paid. The same draw number reopens at the next slot.
    event DrawCancelled(uint256 indexed epoch, uint256 indexed draw, uint256 tickets, uint256 refunded);
    /// @notice A draw sized by SeasonArc: `amount` is what it gave the draw and `bind` the rule
    ///         that decided it. What leaves the pot is at most that: the prizes owed, which are
    ///         `amount` less the reseed and what the per-winner division leaves over.
    event DrawSized(
        uint256 indexed epoch, uint256 indexed draw, uint80 roundId, uint256 price, uint256 amount,
        SeasonArc.Bind bind
    );
    /// @notice A walk call's progress: tickets ranked so far, and the next tier line to place (3
    ///         when all three are placed). The draw resolves once the ticket scan after it
    ///         finishes; scan calls do not emit this event, so at a large field many calls pass
    ///         with no event before DrawResolved.
    event WalkProgress(uint256 indexed epoch, uint256 placed, uint256 nextBoundary);
    /// @notice A draw's prize per winner and the winners found, by tier: a tier short of its
    ///         count reports its prize per winner with the winners it found.
    event DrawResolved(uint256 indexed epoch, uint256 indexed draw, uint256[3] perHead, uint256[3] winners);
    /// @notice A ticket credited to its owner. `tier` is 0 to 2 for a winner, 3 for a losing ticket
    ///         (amount zero) and 4 for a refund of a cancelled or stalled draw.
    event TicketSettled(uint256 indexed ticket, address indexed player, uint256 amount, uint256 tier);
    event PrizeClaimed(address indexed player, uint256 amount);
    event TreasuryReleased(uint256 indexed epoch, uint256 amount);
    event TreasuryWithdrawn(uint256 amount, address indexed recipient);
    /// @notice The last draw resolved: `toBeneficiary` is what rounding left in the pot, with
    ///         what does not divide of the last draw's short-tier sweep.
    event GameEnded(uint256 indexed draw, uint256 toBeneficiary);
    /// @notice A stall close: what the open draw refunds, what is set aside for the per-ticket
    ///         sweep, and what goes to the beneficiary.
    event StalledOut(uint256 indexed epoch, uint256 refunded, uint256 sweepPool, uint256 toBeneficiary);
    event SweepClaimed(address indexed player, uint256 amount);
    event ResidueClaimed(uint256 amount);

    // ── Types ─────────────────────────────────────────────────────────────────

    enum Phase { PREGAME, OPEN, SETTLING, ENDED }
    enum Status { NONE, OPEN, RESOLVED, REFUNDED }

    /// @notice The economic settings a deployer chooses, bounded in the constructor.
    struct Economics {
        uint16 treasuryBps;   // share of every ticket to the treasury, at most 2,000
        uint16 reseedBps;     // share of every draw but the last returned to the pot, at most 4,000
        uint16 t1PrizeBps;    // tier one's share of a draw; tier three takes what is left
        uint16 t2PrizeBps;    // tier two's share of a draw
        uint16 t1WinBps;      // share of the field winning tier one
        uint16 t2WinBps;      // share of the field winning tier two
        uint16 t3WinBps;      // share of the field winning tier three; the three: at most 2,500
    }

    /// @notice Free tickets for wallets that keep playing, off at zero.
    struct FreeRules {
        uint8 freeMax;    // most free tickets a wallet may get in a draw
        uint8 freeFrom;   // draws a wallet must have played before it gets free tickets, which
                          // come only alongside a paid ticket in the same draw
        uint8 freeStep;   // draws played past freeFrom for each further free ticket, up to
                          // freeMax; zero gives freeMax at once
    }

    /// @notice The season clock, set at deploy so a test deployment runs the same bytecode faster.
    struct Timings {
        uint256 drawInterval;   // between slots
        uint256 pickCutoff;     // buying shuts this long before a slot
        uint256 minPickWindow;  // the shortest a buying window may be
        uint256 stallTimeout;   // no completed draw for this long and the game may be closed
        uint256 buyHaltAfter;   // ticket sales stop this long after the last completed draw
        uint256 revealGrace;    // settlement waits this long past the slot for the keeper to open
                                // every ticket, unless every ticket is open sooner
    }

    struct Epoch {
        uint32  draw;       // the draw number this epoch was for
        Status  status;
        uint64  slot;       // the settlement instant
        uint32  tickets;    // every ticket in the draw, free tickets included
        uint32  free;       // free tickets: in the field and ranked, but no money and not sized on
        uint32  firstTicket; // the first ticket id of the draw; its ids run on to the last issued
        uint32  revealed;   // tickets whose prediction is known: opened, or bought in the open
        uint128 price;      // the settled feed answer, set when settlement starts
        uint256[3] perHead; // prize per winner, by tier
        uint64[3] bBucket;  // tier lines: the bucket holding the line's last winner, or ALL if
                            // the opened tickets run out before the line ...
        uint32[3] bId;      // ... and the highest ticket id in that bucket that is inside the line
    }

    /// @dev The prediction is not stored here: it sits in pickWords, eight to a word, so the
    ///      settlement scan reads eight tickets a read.
    struct Ticket {
        address owner;
        uint32  epoch;
        bool    settled;
        uint64  paid;       // what it cost, for a refund
    }

    /// @notice The settlement scan that finds, for each tier line, the ticket id where the line
    ///         falls inside its bucket. It reads ticket ids upward from the draw's first.
    struct Scan {
        uint32 next;        // the next ticket id to read
        uint32 end;         // one past the draw's last ticket id; zero while no scan is running
        uint32[3] left;     // for each line: tickets of its bucket still to count; zero when found
    }

    /// @notice A wallet's record.
    /// @dev    drawsPlayed, tickets and qualTickets still count lastEpoch if it was refunded,
    ///         until the wallet's next buy corrects them; claimSweep and freeTicketsFor (which
    ///         needs a buy in the open draw) allow for this, and any new reader of these counters
    ///         must too.
    struct Player {
        uint32  lastEpoch;      // the most recent epoch this wallet bought into
        uint32  epochTickets;   // tickets it holds in lastEpoch
        uint32  drawsPlayed;    // epochs bought into, less those refunded (see @dev)
        uint32  tickets;        // tickets in those epochs (see @dev)
        uint32  lastBucket;     // its last revealed paid prediction, reused by a zero seal
        uint32  lastPickId;     // the ticket that set lastBucket: only a later ticket replaces it
        bool    sweepClaimed;
        uint32  qualTickets;    // tickets bought in its first FREE_FROM draws played (see @dev)
        uint256 unclaimed;      // credited prizes and refunds, not yet withdrawn
    }

    struct Walk {
        uint256 down;       // next bucket to scan going down (inclusive)
        uint256 up;         // next bucket to scan going up (inclusive)
        uint256 dCand;      // nearest occupied bucket found below, when dFound
        uint256 uCand;      // nearest occupied bucket found above, when uFound
        uint32  placed;     // tickets ranked so far
        uint8   next;       // the next tier line to place, 0 to 3
        bool    dFound;
        bool    uFound;
        bool    dDone;
        bool    uDone;
    }

    // ── Constants ─────────────────────────────────────────────────────────────

    uint256 internal constant BPS = 10_000;
    /// @notice How long after the slot a round may be published when its firstness cannot be
    ///         proven (across a feed proxy's phase boundary).
    uint256 public constant PINNED_ROUND_TOLERANCE = 1 hours;
    uint256 internal constant SEQUENCER_GRACE = 1 hours;
    /// @notice Work units one settlement call may spend: each walk step and each occupied bucket
    ///         ranked is one unit, and each word of the ticket scan (eight tickets) is
    ///         SCAN_WORD_UNITS.
    uint256 public constant WALK_BUDGET = 1_200;
    /// @notice The longest `locked` a buy may carry. A drand lock of a prediction and secret, as
    ///         script/opener/lock.mjs makes it, is 641 bytes.
    uint256 public constant MAX_LOCK_BYTES = 1_024;
    /// @notice Work units charged for each word of the ticket scan. A word reads and checks eight
    ///         tickets, which costs several walk steps' gas.
    uint256 internal constant SCAN_WORD_UNITS = 4;
    /// @notice A prediction takes 32 bits of a pick word, eight to a word. MAX_PREDICTION is held
    ///         to 2**28, so it always fits; zero in a lane means no known pick (unopened).
    uint256 internal constant PICK_BITS = 32;
    uint256 internal constant PICKS_PER_WORD = 8;
    uint256 internal constant PICK_MASK = 0xFFFFFFFF;
    /// @notice A tier line's bucket when the opened tickets run out before the line: every opened
    ///         ticket is inside it.
    uint64 internal constant ALL = type(uint64).max;

    // ── Immutables ────────────────────────────────────────────────────────────

    IERC20  internal immutable USDC;
    AggregatorV3Interface public immutable PRICE_FEED;
    /// @notice The L2 sequencer uptime feed, or zero on a chain without one.
    address public immutable SEQUENCER_FEED;
    address public immutable BENEFICIARY;

    uint256 public immutable TICKET_PRICE;
    uint256 public immutable TOTAL_DRAWS;
    uint256 public immutable OPENING_BPS;
    uint256 public immutable MAX_FIELD;
    uint256 public immutable MIN_FIELD;
    uint256 public immutable MAX_TICKETS_PER_WALLET;
    /// @notice One prediction step, in feed units: a prediction of n means n * PRICE_STEP.
    uint256 public immutable PRICE_STEP;
    /// @notice The highest prediction a ticket may carry, in steps. It bounds how far a settlement
    ///         walk can have to look.
    uint256 public immutable MAX_PREDICTION;

    uint256 public immutable TREASURY_BPS;
    uint256 public immutable RESEED_BPS;
    uint256 public immutable T1_PRIZE_BPS;
    uint256 public immutable T2_PRIZE_BPS;
    uint256 public immutable T1_WIN_BPS;
    uint256 public immutable T2_WIN_BPS;
    uint256 public immutable T3_WIN_BPS;
    uint256 public immutable FREE_MAX;
    uint256 public immutable FREE_FROM;
    uint256 public immutable FREE_STEP;

    uint256 public immutable DRAW_INTERVAL;
    uint256 public immutable PICK_CUTOFF;
    uint256 public immutable MIN_PICK_WINDOW;
    uint256 public immutable STALL_TIMEOUT;
    uint256 public immutable BUY_HALT_AFTER;
    uint256 public immutable REVEAL_GRACE;

    // ── State ─────────────────────────────────────────────────────────────────

    /// @notice PREGAME until startGame; OPEN while a draw takes tickets or awaits settlement;
    ///         SETTLING while a settlement walk spans calls; ENDED for good.
    Phase   public phase;
    /// @notice The draw number now open, 1 to TOTAL_DRAWS.
    uint256 public currentDraw;
    /// @notice The attempt at it: a cancelled draw reruns as a new epoch with the same draw number.
    uint256 public currentEpoch;
    /// @notice Tickets ever issued, free ones included; ticket ids run from 1 to this.
    uint256 public ticketCount;
    uint256 internal scheduleAnchor;
    /// @notice When a draw last resolved, or before the first, the starting point startGame sets;
    ///         the stall clock and the buy halt both read it. A cancelled draw does not move it,
    ///         because a cancelled draw has not completed anything.
    uint256 internal lastCompletedAt;

    /// @notice Money held for future prizes.
    uint256 public prizePot;
    /// @notice Treasury released by resolved draws and not yet withdrawn.
    uint256 public treasuryBalance;
    /// @notice The open epoch's treasury share, released when that draw resolves and returned
    ///         to its buyers if it does not.
    uint256 public treasuryEscrow;
    /// @notice What the open epoch's tickets cost in total, at the price each paid.
    uint256 internal openPaid;
    /// @notice Prizes of settled draws not yet credited to a winner. A draw's prizes are counted
    ///         here from the moment its settlement starts, before a walk that spans calls ends.
    uint256 public prizesOwed;
    /// @notice Refunds of cancelled or stalled draws not yet credited to a buyer.
    uint256 public refundsOwed;
    /// @notice Prizes and refunds credited to players and not yet withdrawn.
    uint256 public totalUnclaimed;

    /// @notice What the last settled draw was sized to; scaled by the field, it anchors the next.
    uint256 public lastPaidAmount;
    /// @notice Paid tickets in the last settled draw.
    uint256 public lastFieldSize;

    /// @notice Paid tickets in draws that resolved; a stall close's sweep, or the last draw's
    ///         short tiers, is shared over these.
    uint256 public totalTicketsSold;
    /// @notice After a stall close, or the last draw's short tiers, what each resolved ticket's
    ///         holder may claim per ticket.
    uint256 public sweepRate;
    /// @notice After a stall close, or the last draw's short tiers, what is set aside for the
    ///         sweep and still unclaimed.
    uint256 public sweepPool;
    /// @notice The epoch a stall close refunded, or zero.
    uint256 public stalledEpoch;
    /// @notice Owed to the beneficiary: rounding left at a normal ending, and the undivided
    ///         remainder of a stall sweep or of the last draw's short-tier sweep.
    uint256 public beneficiaryOwed;

    Walk internal walk;
    Scan internal scan;

    mapping(uint256 => Epoch) internal epochs;
    mapping(uint256 => Ticket) public tickets;
    mapping(address => Player) public players;
    /// @notice Free tickets a wallet has taken in an epoch: the epoch above bit 32, the count below.
    mapping(address => uint256) internal freeTaken;
    /// @notice The seal of a ticket whose pick is not yet opened; zero once opened, and for a
    ///         ticket bought in the open.
    mapping(uint256 => bytes32) internal sealOf;
    /// @notice Known predictions, eight to a word by ticket id. Zero is no known pick.
    mapping(uint256 => uint256) internal pickWords;
    /// @notice Opened tickets in each bucket, per epoch.
    mapping(uint256 => mapping(uint256 => uint256)) internal bucketCount;
    /// @notice One bit per bucket, 256 buckets to a word.
    mapping(uint256 => mapping(uint256 => uint256)) internal bitmap;
    /// @notice One bit per non-empty bitmap word, so the walk crosses empty price ranges 65,536
    ///         buckets at a time.
    mapping(uint256 => mapping(uint256 => uint256)) internal summary;

    // ── Constructor ───────────────────────────────────────────────────────────

    /**
     * @param usdc           The settlement token (six decimals). Must hold code.
     * @param priceFeed      The Chainlink price feed the game predicts. Must hold code. Fixed
     *                       for the life of the contract.
     * @param sequencerFeed  The L2 sequencer uptime feed, or zero. If set, must hold code.
     *                       Fixed for the life of the contract.
     * @param beneficiary    Receives what rounding leaves at a normal ending, what a stall
     *                       close's or the last draw's per-ticket share leaves over, and any
     *                       surplus after the game has ended.
     * @param ticketPrice    In USDC units, at most a third of 2**64 - 1 (a ticket's record holds
     *                       its price in 64 bits; the third is kept as headroom).
     * @param totalDraws     Draws in the season, 4 to 156.
     * @param openingBps     Share of the pot the first draw is sized to, 1,000 to 5,000.
     * @param maxField       Most tickets one draw accepts, at most 1,111,110.
     * @param minField       Fewest tickets a draw needs to run, at most maxField, and enough
     *                       that tiers two and three each have a winner.
     * @param maxPerWallet   Most paid tickets one wallet may hold in one draw, at most maxField;
     *                       free tickets come on top.
     * @param priceStep      One prediction step in feed units, at most 1e30.
     * @param maxPrediction  The highest prediction in steps, at most 2**28.
     * @param t              The season clock: interval, pick cutoff, shortest buying window,
     *                       stall timeout, sales stop and the grace for opening picks.
     * @param e              The money settings: treasury, reseed, tier shares of the prize and
     *                       of the field.
     * @param l              Free tickets for wallets that keep playing, off at zero.
     */
    constructor(
        address usdc,
        address priceFeed,
        address sequencerFeed,
        address beneficiary,
        uint256 ticketPrice,
        uint256 totalDraws,
        uint256 openingBps,
        uint256 maxField,
        uint256 minField,
        uint256 maxPerWallet,
        uint256 priceStep,
        uint256 maxPrediction,
        Timings memory t,
        Economics memory e,
        FreeRules memory l
    ) {
        if (usdc == address(0) || priceFeed == address(0)) revert InvalidAddress();
        if (beneficiary == address(0) || beneficiary == address(this)) revert InvalidAddress();
        if (beneficiary == usdc || beneficiary == priceFeed) revert InvalidAddress();
        // EVERY ADDRESS THE GAME CALLS HOLDS CODE. A mistyped token, feed or sequencer feed, or a
        // SeasonArc link to an empty address, would deploy a game that cannot run.
        if (usdc.code.length == 0 || priceFeed.code.length == 0) revert InvalidAddress();
        if (sequencerFeed != address(0) && sequencerFeed.code.length == 0) revert InvalidAddress();
        if (address(SeasonArc).code.length == 0) revert InvalidAddress();

        if (ticketPrice == 0 || ticketPrice > type(uint64).max / 3) revert BadSetting();
        if (totalDraws < 4 || totalDraws > 156) revert BadSetting();
        if (openingBps < 1_000 || openingBps > 5_000) revert BadSetting();
        if (maxField == 0 || maxField > 1_111_110) revert BadSetting();
        if (minField == 0 || minField > maxField) revert BadSetting();
        if (maxPerWallet == 0 || maxPerWallet > maxField) revert BadSetting();
        if (priceStep == 0 || priceStep > 1e30) revert BadSetting();
        // A CEILING ON PREDICTIONS BOUNDS THE WALK. Without one, a field holding a few far-off
        // predictions could leave the walk crossing empty price range for longer than anyone
        // would pay to settle it. At 2**28 the walk crosses about 4,096 summary words a side.
        if (maxPrediction == 0 || maxPrediction > 2 ** 28) revert BadSetting();

        if (e.treasuryBps > 2_000 || e.reseedBps > 4_000) revert BadSetting();
        if (e.t1PrizeBps == 0 || e.t2PrizeBps == 0) revert BadSetting();
        if (uint256(e.t1PrizeBps) + e.t2PrizeBps + e.reseedBps >= BPS) revert BadSetting();
        if (e.t1WinBps == 0 || e.t2WinBps == 0 || e.t3WinBps == 0) revert BadSetting();
        // THE TIER SHARES ADD TO AT MOST A QUARTER OF THE FIELD (a tenth as shipped). The tiers
        // are exact counts, not a band that stretches; counts round down, and only the
        // one-winner-a-tier floor can lift a small field above its share. Settlement gas at the
        // field cap was measured at a quarter as well as at the shipped tenth (GAS.md).
        if (uint256(e.t1WinBps) + e.t2WinBps + e.t3WinBps > 2_500) revert BadSetting();
        // TIERS TWO AND THREE HOLD A WHOLE TICKET'S SHARE AT THE MINIMUM FIELD. The counts are
        // cumulative shares rounded down, so a floor can still decide a small field's count: at
        // the shipped shares tier one takes its floor below 100 tickets. Tier three's floor is
        // reached only in a field under 30, which needs tier shares that allow a minimum field
        // under 30; the shipped ones do not. A field of 20 has one winner in each tier only
        // through the floors (winnerCounts).
        if (minField * e.t2WinBps < BPS || minField * e.t3WinBps < BPS) revert BadSetting();
        // THE GATE OPENS INSIDE THE SEASON. Free tickets need a gate and a gate needs free
        // tickets; a step means nothing without a gate.
        if (l.freeMax > 100 || l.freeFrom >= totalDraws || (l.freeFrom == 0) != (l.freeMax == 0)
            || (l.freeFrom == 0 && l.freeStep != 0)) revert BadSetting();

        if (t.drawInterval == 0 || t.pickCutoff == 0 || t.minPickWindow == 0
            || t.stallTimeout == 0 || t.buyHaltAfter == 0) revert BadSetting();
        if (t.revealGrace == 0) revert BadSetting();
        // A DRAW SETTLED AT THE END OF ITS OPENING WAIT CAN STILL OPEN THE NEXT ON THE NEXT SLOT,
        // which needs the wait, a full buying window and the cutoff to fit inside one interval;
        // otherwise one ticket left sealed a draw would cost the season a slot every draw. The
        // settle still has to land inside what is left over (23 hours as shipped, one second at
        // the edge this accepts), or the next draw takes the slot after.
        if (t.revealGrace + t.pickCutoff + t.minPickWindow >= t.drawInterval) revert BadSetting();
        // MORE THAN THREE INTERVALS, so a short keeper outage does not let a stranger close a live
        // game.
        if (t.stallTimeout <= 3 * t.drawInterval) revert BadSetting();
        // SALES STOP BEFORE THE STALL, AND NOT INSIDE A HEALTHY DRAW'S BUYING WINDOW. After a draw
        // resolves, the next one's picks close at most one interval and one buying window later
        // (a late settlement skips to the first slot that leaves a full window), so the stop must
        // come no sooner than that.
        if (t.buyHaltAfter < t.drawInterval + t.minPickWindow || t.buyHaltAfter >= t.stallTimeout) {
            revert BadSetting();
        }

        USDC = IERC20(usdc);
        PRICE_FEED = AggregatorV3Interface(priceFeed);
        SEQUENCER_FEED = sequencerFeed;
        BENEFICIARY = beneficiary;
        TICKET_PRICE = ticketPrice;
        TOTAL_DRAWS = totalDraws;
        OPENING_BPS = openingBps;
        MAX_FIELD = maxField;
        MIN_FIELD = minField;
        MAX_TICKETS_PER_WALLET = maxPerWallet;
        PRICE_STEP = priceStep;
        MAX_PREDICTION = maxPrediction;
        TREASURY_BPS = e.treasuryBps;
        RESEED_BPS = e.reseedBps;
        T1_PRIZE_BPS = e.t1PrizeBps;
        T2_PRIZE_BPS = e.t2PrizeBps;
        T1_WIN_BPS = e.t1WinBps;
        T2_WIN_BPS = e.t2WinBps;
        T3_WIN_BPS = e.t3WinBps;
        FREE_MAX = l.freeMax;
        FREE_FROM = l.freeFrom;
        FREE_STEP = l.freeStep;
        DRAW_INTERVAL = t.drawInterval;
        PICK_CUTOFF = t.pickCutoff;
        MIN_PICK_WINDOW = t.minPickWindow;
        STALL_TIMEOUT = t.stallTimeout;
        BUY_HALT_AFTER = t.buyHaltAfter;
        REVEAL_GRACE = t.revealGrace;
    }

    /// @notice Disabled. The owner starts the game and withdraws the treasury; neither should
    ///         become unreachable.
    function renounceOwnership() public view override onlyOwner { revert RenounceDisabled(); }

    // ── Opening and schedule ──────────────────────────────────────────────────

    /// @notice Opens the first draw. Only once, by the owner.
    /// @param firstSlot The first draw's settlement instant: at least PICK_CUTOFF plus
    ///        MIN_PICK_WINDOW from now and at most 30 days from now. Every later slot is this plus
    ///        a whole number of draw intervals.
    function startGame(uint256 firstSlot) external onlyOwner {
        if (phase != Phase.PREGAME) revert WrongPhase();
        if (firstSlot < block.timestamp + PICK_CUTOFF + MIN_PICK_WINDOW) revert TooEarly();
        if (firstSlot > block.timestamp + 30 days) revert BadSetting();
        scheduleAnchor = firstSlot;
        // THE STALL CLOCK STARTS ONE INTERVAL BEFORE THE FIRST SLOT (or now, if that is later), as
        // if a draw had just completed there. Started at once, a first slot further off than
        // STALL_TIMEOUT would let anyone close the game before draw one could run.
        lastCompletedAt = firstSlot > block.timestamp + DRAW_INTERVAL
            ? firstSlot - DRAW_INTERVAL
            : block.timestamp;
        currentDraw = 1;
        phase = Phase.OPEN;
        emit GameStarted(firstSlot);
        _openEpoch(firstSlot);
    }

    /// @notice When picks close for the open draw.
    function picksCloseAt() public view returns (uint256) {
        if (currentEpoch == 0) return 0;
        return epochs[currentEpoch].slot - PICK_CUTOFF;
    }

    /// @notice The first slot on the schedule that leaves a full buying window from now.
    function _nextSlot() internal view returns (uint256) {
        uint256 earliest = block.timestamp + MIN_PICK_WINDOW + PICK_CUTOFF;
        if (earliest <= scheduleAnchor) return scheduleAnchor;
        uint256 k = (earliest - scheduleAnchor + DRAW_INTERVAL - 1) / DRAW_INTERVAL;
        return scheduleAnchor + k * DRAW_INTERVAL;
    }

    function _openEpoch(uint256 slot) internal {
        uint256 id = ++currentEpoch;
        Epoch storage e = epochs[id];
        e.draw = uint32(currentDraw);
        e.status = Status.OPEN;
        e.slot = uint64(slot);
        e.firstTicket = uint32(ticketCount + 1);
        emit EpochOpened(id, currentDraw, slot);
    }

    // ── Buying ────────────────────────────────────────────────────────────────

    /// @notice Buys a ticket with a SEALED pick. `sealedPicks` is keccak256(abi.encode(buyer,
    ///         prediction, secret)); `locked` is the prediction and secret encrypted to a future
    ///         drand round (not read by the contract, kept in the event for the keeper). The pick
    ///         is opened with reveal: by the buyer at any time, by anyone once picks have closed.
    ///         The secret must be fresh and random for every ticket: the predictions are few, so a
    ///         guessable secret, or one reused with the same prediction, gives the pick away. A
    ///         ticket still sealed when the draw settles counts in the field and cannot win. A zero
    ///         `sealedPicks` buys in the open at this wallet's last opened paid prediction (reverts
    ///         BadPrediction if there is none). Costs TICKET_PRICE.
    ///         FREE TICKETS COME WITH THE BUY. A wallet past the played-draws gate gets a free ticket
    ///         with the paid one when freeTicketsFor allows it, in the same call: sealed with
    ///         `freeSeal` and `freeLocked` if `freeSeal` is set, else on the paid ticket's pick (its
    ///         seal, or its prediction when bought in the open). A free ticket takes its own place
    ///         in the tie order, right after the paid ticket, and brings no money. freeTicketsFor
    ///         reads 0 before a wallet's first paid ticket in a draw, so a client sends `freeSeal`
    ///         and `freeLocked` whenever the wallet may be past the gate; an unused pair is ignored.
    ///         THE BUY NAMES ITS EPOCH. `epoch` must be currentEpoch, or the buy reverts
    ///         PicksClosed: a buy that lands after its draw has settled or been refunded is
    ///         refused, not taken into the next draw, where its lock would already be open.
    function buyTicket(uint256 epoch, bytes32 sealedPicks, bytes calldata locked, bytes32 freeSeal, bytes calldata freeLocked) external nonReentrant returns (uint256) {
        return _buy(epoch, sealedPicks, locked, freeSeal, freeLocked, false);
    }

    /// @notice As buyTicket, paid from the caller's credited balance (prizes and refunds) rather
    ///         than a transfer; reverts InsufficientBalance if it is short.
    function buyTicketWithWinnings(uint256 epoch, bytes32 sealedPicks, bytes calldata locked, bytes32 freeSeal, bytes calldata freeLocked) external nonReentrant returns (uint256) {
        return _buy(epoch, sealedPicks, locked, freeSeal, freeLocked, true);
    }

    function _buy(uint256 epochId, bytes32 sealedPicks, bytes calldata locked, bytes32 freeSeal, bytes calldata freeLocked, bool fromWinnings) internal returns (uint256 id) {
        if (phase != Phase.OPEN) revert WrongPhase();
        Epoch storage e = epochs[epochId];
        if (epochId != currentEpoch || block.timestamp >= uint256(e.slot) - PICK_CUTOFF) revert PicksClosed();
        if (locked.length > MAX_LOCK_BYTES || freeLocked.length > MAX_LOCK_BYTES) revert LockTooLong();
        // A GAME NOBODY IS RUNNING STOPS SELLING. Only once a draw has resolved: before that,
        // a game still looking for its first draw with MIN_FIELD tickets must be able to take
        // tickets.
        if (totalTicketsSold > 0 && block.timestamp > lastCompletedAt + BUY_HALT_AFTER) revert GameStalled();
        if (e.tickets >= MAX_FIELD) revert FieldFull();

        Player storage p = players[msg.sender];
        uint256 prediction;
        if (sealedPicks == bytes32(0)) {
            prediction = p.lastBucket;
            if (prediction == 0) revert BadPrediction();
        }

        if (p.lastEpoch != epochId) {
            // A REFUNDED DRAW WAS NOT PLAYED. Counted at the buy, corrected here at the next one,
            // so a wallet cannot qualify for free tickets on draws that never ran.
            if (p.lastEpoch != 0 && epochs[p.lastEpoch].status == Status.REFUNDED) {
                if (p.drawsPlayed <= FREE_FROM) p.qualTickets -= p.epochTickets;
                p.drawsPlayed -= 1;
                p.tickets -= p.epochTickets;
            }
            p.lastEpoch = uint32(epochId);
            p.epochTickets = 0;
            p.drawsPlayed += 1;
        }
        if (p.epochTickets >= MAX_TICKETS_PER_WALLET) revert WalletLimit();

        uint256 price = TICKET_PRICE;
        uint256 slice = (price * TREASURY_BPS) / BPS;
        if (fromWinnings) {
            if (p.unclaimed < price) revert InsufficientBalance();
            p.unclaimed -= price;
            totalUnclaimed -= price;
        } else {
            _receive(msg.sender, price);
        }
        treasuryEscrow += slice;
        prizePot += price - slice;
        openPaid += price;

        p.epochTickets += 1;
        p.tickets += 1;
        if (p.drawsPlayed <= FREE_FROM) p.qualTickets += 1;

        e.tickets += 1;
        id = _issue(epochId, price, sealedPicks);
        if (prediction != 0) {
            _file(epochId, e, id, prediction);
            p.lastBucket = uint32(prediction);
            p.lastPickId = uint32(id);
        }
        emit TicketBought(id, msg.sender, epochId, sealedPicks, prediction, price, fromWinnings, locked);

        if (freeTicketsFor(msg.sender) > 0 && e.tickets < MAX_FIELD) {
            bytes32 seal = freeSeal == bytes32(0) ? sealedPicks : freeSeal;
            uint256 fp = freeSeal == bytes32(0) ? prediction : 0;
            uint256 fid = _issue(epochId, 0, seal);
            if (fp != 0) _file(epochId, e, fid, fp);
            e.tickets += 1;
            e.free += 1;
            uint256 taken = freeTaken[msg.sender];
            freeTaken[msg.sender] = (epochId << 32) | ((taken >> 32 == epochId ? uint32(taken) : 0) + 1);
            emit TicketBought(fid, msg.sender, epochId, seal, fp, 0, false, freeSeal == bytes32(0) ? locked : freeLocked);
        }
    }

    /// @notice Issues the next ticket id to the caller, sealed if `sealedPicks` is set.
    function _issue(uint256 epochId, uint256 paid, bytes32 sealedPicks) internal returns (uint256 id) {
        id = ++ticketCount;
        tickets[id] = Ticket({owner: msg.sender, epoch: uint32(epochId), settled: false, paid: uint64(paid)});
        if (sealedPicks != bytes32(0)) sealOf[id] = sealedPicks;
    }

    /// @notice Records an opened pick: sets its lane, counts it in its bucket and marks the bucket
    ///         occupied for the walk.
    function _file(uint256 epochId, Epoch storage e, uint256 id, uint256 prediction) internal {
        uint256 slot = id / PICKS_PER_WORD;
        pickWords[slot] |= prediction << ((id % PICKS_PER_WORD) * PICK_BITS);
        bucketCount[epochId][prediction] += 1;
        uint256 wIdx = prediction >> 8;
        uint256 word = bitmap[epochId][wIdx];
        if (word == 0) summary[epochId][wIdx >> 8] |= uint256(1) << (wIdx & 255);
        bitmap[epochId][wIdx] = word | (uint256(1) << (prediction & 255));
        e.revealed += 1;
    }

    /// @notice The opened prediction of a ticket, or zero if it is still sealed.
    function pickOf(uint256 ticketId) public view returns (uint256) {
        return (pickWords[ticketId / PICKS_PER_WORD] >> ((ticketId % PICKS_PER_WORD) * PICK_BITS)) & PICK_MASK;
    }

    /**
     * @notice Opens sealed picks. For each ticket, `predictions[i]` and `secrets[i]` must hash,
     *         with the ticket's owner, to the seal it was bought with. The buyer may open at any
     *         time while the draw is open; anyone may once picks have closed, which is how the
     *         keeper opens every ticket after drand releases the key. A ticket already open, or an
     *         id with no seal, is skipped; a still-sealed ticket of an earlier draw, a wrong seal
     *         or a prediction out of range reverts the whole call. Opening ends when settlement
     *         starts: a ticket still sealed then counts in the field and cannot win.
     */
    function reveal(uint256[] calldata ids, uint256[] calldata predictions, bytes32[] calldata secrets) external nonReentrant {
        if (phase != Phase.OPEN) revert WrongPhase();
        if (ids.length != predictions.length || ids.length != secrets.length) revert BadReveal();
        uint256 epochId = currentEpoch;
        Epoch storage e = epochs[epochId];
        bool closed = block.timestamp >= uint256(e.slot) - PICK_CUTOFF;
        for (uint256 i; i < ids.length; i++) {
            uint256 id = ids[i];
            bytes32 seal = sealOf[id];
            if (seal == bytes32(0)) continue;
            Ticket storage t = tickets[id];
            if (t.epoch != epochId) revert BadReveal();
            if (!closed && t.owner != msg.sender) revert TooEarly();
            uint256 prediction = predictions[i];
            if (prediction == 0 || prediction > MAX_PREDICTION) revert BadPrediction();
            if (keccak256(abi.encode(t.owner, prediction, secrets[i])) != seal) revert BadReveal();
            delete sealOf[id];
            _file(epochId, e, id, prediction);
            if (t.paid > 0) {
                Player storage p = players[t.owner];
                if (id > p.lastPickId) { p.lastBucket = uint32(prediction); p.lastPickId = uint32(id); }
            }
            emit PicksRevealed(id, prediction);
        }
    }

    /// @notice What a ticket costs: one price all season.
    function quoteTicket(address) external view returns (uint256) {
        return TICKET_PRICE;
    }

    /// @notice Free tickets `who` may still get in the open draw, each with a paid buy: to a
    ///         wallet holding a paid ticket in it that played at least FREE_FROM draws before it,
    ///         one, and one more for each FREE_STEP draws played past FREE_FROM, up to FREE_MAX
    ///         (with FREE_STEP zero, FREE_MAX at once), less what it has taken in this draw. Never
    ///         more than its usual buy (its average tickets a draw over the FREE_FROM draws it
    ///         qualified on, rounded down), so a wallet that qualified on small buys cannot take
    ///         many free tickets by buying big later.
    /// @dev    A buy brings at most one free ticket, so a wallet holds no more free tickets in a
    ///         draw than paid ones, whatever this returns.
    function freeTicketsFor(address who) public view returns (uint256) {
        if (FREE_MAX == 0) return 0;
        Player storage p = players[who];
        // FREE TICKETS COME WITH A PAID ONE. A wallet that stops paying stops getting them, and
        // its first buy in a draw has already taken a refunded draw off its count.
        if (p.lastEpoch != currentEpoch || p.epochTickets == 0) return 0;
        uint256 played = p.drawsPlayed - 1;
        if (played < FREE_FROM) return 0;
        uint256 n = FREE_STEP == 0 ? FREE_MAX : 1 + (played - FREE_FROM) / FREE_STEP;
        if (n > FREE_MAX) n = FREE_MAX;
        uint256 usual = p.qualTickets / FREE_FROM;
        if (n > usual) n = usual;
        uint256 taken = freeTaken[who];
        uint256 had = taken >> 32 == currentEpoch ? uint32(taken) : 0;
        return n > had ? n - had : 0;
    }

    // ── Settlement ────────────────────────────────────────────────────────────

    /**
     * @notice Settles the open draw against `roundId`, the first round of PRICE_FEED published at
     *         or after the draw's slot. Anyone may call it once the slot has passed and every
     *         ticket is open, or REVEAL_GRACE has run past the slot (TooEarly before then). A draw
     *         under MIN_FIELD, or in which no ticket was opened, is cancelled instead and needs no
     *         round. A draw before the last that SeasonArc sizes to zero is also cancelled and
     *         refunded, once a valid round is named; with MIN_FIELD tickets' money in the pot that
     *         is not expected to happen, and the branch keeps a draw from running for zero prizes.
     *         To find the round, walk back from latestRoundData until a round predates the slot,
     *         and take the round after it.
     *         Reverts BadRound if that round's answer is at or beyond the aggregator's bounds; no
     *         later round of the same phase can stand in for it (KNOWN_ISSUES 6 and 7).
     */
    function settleDraw(uint80 roundId) external nonReentrant {
        if (phase != Phase.OPEN) revert WrongPhase();
        uint256 epochId = currentEpoch;
        Epoch storage e = epochs[epochId];
        if (block.timestamp < e.slot) revert TooEarly();
        uint256 n = e.tickets;
        // FREE TICKETS ARE RANKED BUT NOT SIZED ON. The minimum field, the income, the anchor's
        // scaling and the tier counts all count paid tickets; the walk ranks every ticket.
        uint256 paid = n - e.free;
        if (paid < MIN_FIELD) {
            _cancelOpen(epochId, e);
            return;
        }
        // SETTLEMENT WAITS FOR THE OPENING. A ticket still sealed when settlement starts cannot
        // win, so until every ticket is open the draw waits REVEAL_GRACE past its slot for the
        // keeper. Without the wait, anyone could settle part-way through the opening.
        if (e.revealed < n && block.timestamp < uint256(e.slot) + REVEAL_GRACE) revert TooEarly();
        // A DRAW NOBODY OPENED A TICKET IN CANNOT PAY ANYONE: it is cancelled and refunded, as if
        // under the minimum field.
        if (e.revealed == 0) {
            _cancelOpen(epochId, e);
            return;
        }

        _checkSequencer();
        uint256 price = _readPinnedPrice(roundId, e.slot);
        if (price == 0 || price > type(uint128).max) revert BadRound();

        // SIZING. Income is what the paid field brought at the ticket price, net of the treasury.
        uint256 income = (paid * TICKET_PRICE * (BPS - TREASURY_BPS)) / BPS;
        uint256 anchor = lastPaidAmount;
        if (anchor > 0 && lastFieldSize > 0) {
            anchor = (anchor * paid) / lastFieldSize;
            // A scaled anchor of zero would read to SeasonArc as the season's first draw.
            if (anchor == 0) anchor = 1;
        }
        uint256 draw = currentDraw;
        bool closing = draw >= TOTAL_DRAWS;
        (uint256 amount, SeasonArc.Bind bind) = SeasonArc.size(
            prizePot, anchor, TOTAL_DRAWS - draw + 1, income, RESEED_BPS, OPENING_BPS
        );
        if (amount == 0 && !closing) {
            _cancelOpen(epochId, e);
            return;
        }
        emit DrawSized(epochId, draw, roundId, price, amount, bind);
        lastPaidAmount = amount;
        lastFieldSize = paid;

        // THE SPLIT. Every draw but the last withholds the reseed; the last pays it out across
        // the tiers in the same proportions, so the closing draw keeps the season's shape.
        uint256 base = closing ? BPS - RESEED_BPS : BPS;
        uint256 reseed = closing ? 0 : (amount * RESEED_BPS) / BPS;
        uint256[3] memory pools;
        pools[0] = (amount * T1_PRIZE_BPS) / base;
        pools[1] = (amount * T2_PRIZE_BPS) / base;
        pools[2] = amount - reseed - pools[0] - pools[1];

        uint256[3] memory counts = winnerCounts(paid);
        uint256 owed;
        for (uint256 i; i < 3; i++) {
            uint256 each = pools[i] / counts[i];
            e.perHead[i] = each;
            owed += each * counts[i];
        }
        // Only what is owed leaves the pot: the reseed and what the per-head division leaves stay.
        prizePot -= owed;
        prizesOwed += owed;
        e.price = uint128(price);

        {
            // A price above the ceiling starts the down side at the ceiling; nothing above it is
            // occupied.
            uint256 at = price / PRICE_STEP;
            walk = Walk({
                down: at > MAX_PREDICTION ? MAX_PREDICTION : at, up: at + 1, dCand: 0, uCand: 0,
                placed: 0, next: 0, dFound: false, uFound: false, dDone: false, uDone: false
            });
        }
        delete scan;
        phase = Phase.SETTLING;
        _walk(epochId, e, n);
    }

    /// @notice Carries on a settlement walk that did not finish in one call. Anyone may call it.
    function continueSettle() external nonReentrant {
        if (phase != Phase.SETTLING) revert WrongPhase();
        uint256 epochId = currentEpoch;
        Epoch storage e = epochs[epochId];
        if (scan.end != 0) _scan(epochId, e, e.tickets, WALK_BUDGET);
        else _walk(epochId, e, e.tickets);
    }

    /// @notice Winners per tier in a field of `n`: cumulative shares rounded down, with at least
    ///         one winner in each tier, so one extra ticket never adds a tier-one winner early.
    function winnerCounts(uint256 n) public view returns (uint256[3] memory c) {
        uint256 k1 = (n * T1_WIN_BPS) / BPS;
        if (k1 == 0) k1 = 1;
        uint256 k2 = (n * (T1_WIN_BPS + T2_WIN_BPS)) / BPS;
        if (k2 <= k1) k2 = k1 + 1;
        uint256 k3 = (n * (T1_WIN_BPS + T2_WIN_BPS + T3_WIN_BPS)) / BPS;
        if (k3 <= k2) k3 = k2 + 1;
        c[0] = k1;
        c[1] = k2 - k1;
        c[2] = k3 - k2;
    }

    /// @notice The pigeonhole walk. Advances whichever side's next occupied bucket is nearer the
    ///         price, scanning the bitmaps, and places the tier lines as the running count
    ///         crosses them. Spends at most WALK_BUDGET units, then returns; the state it leaves
    ///         is where the next call resumes.
    /// @dev    The third tier line is at most the paid field (the constructor caps winners at a
    ///         quarter of the field), but the opened tickets can run out before a line is placed
    ///         when tickets were left sealed: both sides then finish with lines unplaced, and the
    ///         loop places them at ALL (every opened ticket inside) rather than spending its
    ///         budget without progress.
    function _walk(uint256 epochId, Epoch storage e, uint256 n) internal {
        Walk memory w = walk;
        uint256 price = e.price;
        uint256[3] memory k;
        {
            uint256[3] memory c = winnerCounts(n - e.free);
            k[0] = c[0];
            k[1] = c[0] + c[1];
            k[2] = k[1] + c[2];
        }
        uint256 budget = WALK_BUDGET;
        while (w.next < 3 && budget > 0) {
            // THE OPENED TICKETS RAN OUT BEFORE THE LINES: every opened ticket is inside each line
            // not yet placed.
            if (w.dDone && w.uDone) {
                while (w.next < 3) { e.bBucket[w.next] = ALL; scan.left[w.next] = 0; w.next++; }
                break;
            }
            budget--;
            // Distance to each side's nearest candidate, or to its unscanned frontier.
            uint256 dDist = w.dDone ? type(uint256).max
                : price - (w.dFound ? w.dCand : w.down) * PRICE_STEP;
            uint256 uDist = w.uDone ? type(uint256).max
                : (w.uFound ? w.uCand : w.up) * PRICE_STEP - price;
            bool takeDown;
            if (dDist <= uDist) {
                // A TIE GOES BELOW. The down side is examined first at equal distance.
                if (!w.dFound) { _scanDown(epochId, w); continue; }
                takeDown = true;
            } else {
                if (!w.uFound) { _scanUp(epochId, w); continue; }
                takeDown = false;
            }
            uint256 b = takeDown ? w.dCand : w.uCand;
            uint256 cnt = bucketCount[epochId][b];
            while (w.next < 3 && w.placed + cnt >= k[w.next]) {
                e.bBucket[w.next] = uint64(b);
                // The line falls on this bucket's rank-th opened ticket by id; the scan finds it.
                scan.left[w.next] = uint32(k[w.next] - w.placed);
                w.next++;
            }
            w.placed += uint32(cnt);
            if (takeDown) {
                w.dFound = false;
                if (b == 0) w.dDone = true; else w.down = b - 1;
            } else {
                w.uFound = false;
                w.up = b + 1;
            }
        }
        walk = w;
        emit WalkProgress(epochId, w.placed, w.next);
        if (w.next < 3) return;
        // Lines in a bucket need the scan; lines at ALL do not.
        if (scan.left[0] == 0 && scan.left[1] == 0 && scan.left[2] == 0) {
            _resolve(epochId, e, n);
            return;
        }
        scan.next = e.firstTicket;
        scan.end = uint32(ticketCount + 1);
        _scan(epochId, e, n, budget);
    }

    /// @notice The ticket scan. Reads the draw's ticket ids upward, eight to a word and
    ///         SCAN_WORD_UNITS a word, counting opened tickets in each tier line's bucket until it reaches the
    ///         rank the walk left for the line; that ticket's id is the line's last winner inside
    ///         the bucket. Ties inside a bucket go by ticket id, which is buying order.
    function _scan(uint256 epochId, Epoch storage e, uint256 n, uint256 budget) internal {
        Scan memory sc = scan;
        uint64[3] memory bk = e.bBucket;
        uint256 id = sc.next;
        while (id < sc.end && budget >= SCAN_WORD_UNITS && (sc.left[0] | sc.left[1] | sc.left[2]) != 0) {
            budget -= SCAN_WORD_UNITS;
            uint256 word = pickWords[id / PICKS_PER_WORD];
            uint256 hi = (id / PICKS_PER_WORD + 1) * PICKS_PER_WORD;
            if (hi > sc.end) hi = sc.end;
            for (; id < hi; id++) {
                uint256 pick = (word >> ((id % PICKS_PER_WORD) * PICK_BITS)) & PICK_MASK;
                if (pick == 0) continue;
                for (uint256 i; i < 3; i++) {
                    if (sc.left[i] != 0 && pick == bk[i]) {
                        sc.left[i] -= 1;
                        if (sc.left[i] == 0) e.bId[i] = uint32(id);
                    }
                }
            }
        }
        if ((sc.left[0] | sc.left[1] | sc.left[2]) == 0) {
            delete scan;
            _resolve(epochId, e, n);
            return;
        }
        // The walk counted these tickets, so running out of ids with lines unfound is not expected.
        if (id >= sc.end) revert ScanIncomplete();
        sc.next = uint32(id);
        scan = sc;
    }

    /// @notice Finds the nearest occupied bucket at or below w.down. Reads the bucket's own word,
    ///         then the summary word for the words below it; if that summary range is empty too,
    ///         moves the frontier to the top of the range below and leaves the rest to the next
    ///         unit.
    function _scanDown(uint256 epochId, Walk memory w) internal view {
        uint256 cur = w.down;
        uint256 word = cur >> 8;
        uint256 bit = cur & 255;
        uint256 bits = bitmap[epochId][word]
            & (bit == 255 ? type(uint256).max : (uint256(1) << (bit + 1)) - 1);
        if (bits == 0) {
            uint256 sw = word >> 8;
            uint256 sbits = summary[epochId][sw] & ((uint256(1) << (word & 255)) - 1);
            if (sbits == 0) {
                if (sw == 0) w.dDone = true;
                else w.down = (sw << 16) - 1;
                return;
            }
            word = (sw << 8) | _msb(sbits);
            bits = bitmap[epochId][word];
        }
        w.dCand = (word << 8) | _msb(bits);
        w.dFound = true;
    }

    /// @notice The mirror of _scanDown, upward from w.up.
    /// @dev    It stops at MAX_PREDICTION because reveal refuses anything above it; a path that
    ///         filled a bucket above the ceiling would leave those tickets unranked.
    function _scanUp(uint256 epochId, Walk memory w) internal view {
        uint256 cur = w.up;
        if (cur > MAX_PREDICTION) { w.uDone = true; return; }
        uint256 word = cur >> 8;
        uint256 bits = bitmap[epochId][word] & (type(uint256).max << (cur & 255));
        if (bits == 0) {
            uint256 sw = word >> 8;
            uint256 wb = word & 255;
            uint256 sbits = wb == 255 ? 0 : summary[epochId][sw] & (type(uint256).max << (wb + 1));
            if (sbits == 0) {
                w.up = (sw + 1) << 16;
                return;
            }
            word = (sw << 8) | _lsb(sbits);
            bits = bitmap[epochId][word];
        }
        w.uCand = (word << 8) | _lsb(bits);
        w.uFound = true;
    }

    /// @notice Marks the draw resolved, releases its treasury escrow, and opens the next draw or,
    ///         after the last, ends the season.
    function _resolve(uint256 epochId, Epoch storage e, uint256 n) internal {
        e.status = Status.RESOLVED;
        phase = Phase.OPEN;
        totalTicketsSold += n - e.free;
        lastCompletedAt = block.timestamp;
        openPaid = 0;
        uint256 released = treasuryEscrow;
        treasuryEscrow = 0;
        treasuryBalance += released;
        emit TreasuryReleased(epochId, released);
        uint256[3] memory f = _filled(e, n - e.free);
        {
            // What the short tiers did not pay returns to the pot. In the last draw there is no
            // later draw for it, so it is shared over every paid ticket of the season as a sweep,
            // the same claim the stall close pays, and only the rounding is left: the winners
            // found keep their tier's prize and no lone opened ticket takes the closing pot.
            uint256[3] memory c = winnerCounts(n - e.free);
            uint256 unfilled;
            for (uint256 i; i < 3; i++) unfilled += e.perHead[i] * (c[i] - f[i]);
            if (unfilled > 0) {
                prizesOwed -= unfilled;
                if (currentDraw >= TOTAL_DRAWS) {
                    uint256 sold = totalTicketsSold;
                    sweepRate = unfilled / sold;
                    sweepPool = sweepRate * sold;
                    unfilled -= sweepPool;
                }
                prizePot += unfilled;
            }
        }
        emit DrawResolved(epochId, e.draw, e.perHead, f);

        if (currentDraw >= TOTAL_DRAWS) {
            // The last draw paid the pot out; what is left is rounding.
            uint256 left = prizePot;
            prizePot = 0;
            beneficiaryOwed += left;
            phase = Phase.ENDED;
            emit GameEnded(currentDraw, left);
            return;
        }
        currentDraw += 1;
        _openEpoch(_nextSlot());
    }

    /// @notice Winners actually found per tier. The tiers were sized on the paid field; a ticket
    ///         still sealed at settlement cannot win, so if fewer tickets were opened than the
    ///         lines ask for, the last tiers fill short. What a short tier does not pay goes back
    ///         to the pot, or in the last draw is swept over every paid ticket of the season (see
    ///         _resolve), and the winner number the event reports is the filled one.
    function _filled(Epoch storage e, uint256 paid) internal view returns (uint256[3] memory f) {
        uint256[3] memory c = winnerCounts(paid);
        uint256 got = e.revealed;
        uint256 cum;
        uint256 prev;
        for (uint256 i; i < 3; i++) {
            cum += c[i];
            uint256 upto = cum < got ? cum : got;
            f[i] = upto - prev;
            prev = upto;
        }
    }

    /// @notice Refunds the open epoch in full and reopens the same draw at the next slot.
    function _cancelOpen(uint256 epochId, Epoch storage e) internal {
        uint256 refunded = _refundOpen(e);
        emit DrawCancelled(epochId, e.draw, e.tickets, refunded);
        _openEpoch(_nextSlot());
    }

    /// @notice Marks the open epoch refunded: its ticket money leaves the pot and the escrow and
    ///         becomes refundsOwed, claimed per ticket.
    function _refundOpen(Epoch storage e) internal returns (uint256 paid) {
        paid = openPaid;
        uint256 escrow = treasuryEscrow;
        e.status = Status.REFUNDED;
        prizePot -= paid - escrow;
        treasuryEscrow = 0;
        openPaid = 0;
        refundsOwed += paid;
    }

    // ── Ranking ───────────────────────────────────────────────────────────────

    /// @notice The tier a ticket won (0 to 2) and its prize, or tier 3 and zero if it did not
    ///         win. Reverts with DrawNotResolved unless its draw resolved; a cancelled or stalled
    ///         draw's tickets are refunded instead.
    function tierOf(uint256 ticketId) public view returns (uint256 tier, uint256 prize) {
        Ticket storage t = tickets[ticketId];
        Epoch storage e = epochs[t.epoch];
        if (e.status != Status.RESOLVED) revert DrawNotResolved();
        uint256 price = e.price;
        // A TICKET STILL SEALED AT SETTLEMENT HAS NO PICK, AND LOSES.
        uint256 pick = pickOf(ticketId);
        if (pick == 0) return (3, 0);
        for (uint256 i; i < 3; i++) {
            uint256 B = e.bBucket[i];
            bool inside = B == ALL || (pick == B ? ticketId <= e.bId[i] : _nearer(pick, B, price));
            if (inside) return (i, e.perHead[i]);
        }
        return (3, 0);
    }

    /// @notice True when bucket `a` ranks before bucket `b` (a != b): nearer the price, or at
    ///         equal distance the one below.
    function _nearer(uint256 a, uint256 b, uint256 price) internal view returns (bool) {
        uint256 va = a * PRICE_STEP;
        uint256 vb = b * PRICE_STEP;
        uint256 da = va > price ? va - price : price - va;
        uint256 db = vb > price ? vb - price : price - vb;
        if (da != db) return da < db;
        return a < b;
    }

    // ── Claims ────────────────────────────────────────────────────────────────

    /// @notice Credits each ticket's prize (a resolved draw) or refund (a cancelled or stalled
    ///         draw) to its owner. Anyone may call it for any tickets; ids that do not exist,
    ///         tickets already settled and tickets of a draw still open are skipped.
    function settleTickets(uint256[] calldata ids) external nonReentrant {
        for (uint256 i; i < ids.length; i++) {
            Ticket storage t = tickets[ids[i]];
            if (t.settled || t.owner == address(0)) continue;
            Status s = epochs[t.epoch].status;
            uint256 amount;
            uint256 tier = 3;
            if (s == Status.RESOLVED) {
                (tier, amount) = tierOf(ids[i]);
                prizesOwed -= amount;
            } else if (s == Status.REFUNDED) {
                amount = t.paid;
                refundsOwed -= amount;
                tier = 4;
            } else {
                continue;
            }
            t.settled = true;
            if (amount > 0) {
                players[t.owner].unclaimed += amount;
                totalUnclaimed += amount;
            }
            emit TicketSettled(ids[i], t.owner, amount, tier);
        }
    }

    /// @notice Withdraws everything credited to the caller.
    function claimPrize() external nonReentrant {
        Player storage p = players[msg.sender];
        uint256 amount = p.unclaimed;
        if (amount == 0) revert NothingToClaim();
        p.unclaimed = 0;
        totalUnclaimed -= amount;
        _pay(msg.sender, amount);
        emit PrizeClaimed(msg.sender, amount);
    }

    /// @notice Owner sends released treasury to `recipient`.
    function withdrawTreasury(uint256 amount, address recipient) external onlyOwner nonReentrant {
        if (amount == 0 || amount > treasuryBalance) revert InsufficientBalance();
        if (recipient == address(0)) revert InvalidAddress();
        treasuryBalance -= amount;
        _pay(recipient, amount);
        emit TreasuryWithdrawn(amount, recipient);
    }

    // ── Winding up ────────────────────────────────────────────────────────────

    /**
     * @notice Closes a game that has not completed a draw for STALL_TIMEOUT. Anyone may call it.
     *         The open draw's tickets are refunded in full; what is left in the pot is shared per
     *         ticket among every paid ticket of the draws that resolved.
     *
     *         A DRAW THAT CAN RUN GETS ITS OWN STALL TIMEOUT. From picks closing, the price a draw
     *         will settle on starts to show, and once its slot passes it is known; a close would
     *         let the draw's likely losers take a refund in place of the settlement anyone may
     *         run. So an open draw holding at least MIN_FIELD tickets may be closed only once
     *         STALL_TIMEOUT has also run from its slot, before or after the slot. The wait is
     *         bounded, so a feed or sequencer that does not recover holds the money no longer
     *         than that. Not during a settlement walk.
     */
    function closeStalledGame() external nonReentrant {
        if (phase != Phase.OPEN) revert WrongPhase();
        if (block.timestamp < lastCompletedAt + STALL_TIMEOUT) revert TooEarly();
        uint256 epochId = currentEpoch;
        Epoch storage e = epochs[epochId];
        if (e.tickets - e.free >= MIN_FIELD && block.timestamp < uint256(e.slot) + STALL_TIMEOUT) {
            revert StillSettleable();
        }

        uint256 refunded = _refundOpen(e);
        stalledEpoch = epochId;
        phase = Phase.ENDED;

        uint256 left = prizePot;
        prizePot = 0;
        uint256 sold = totalTicketsSold;
        uint256 toBeneficiary = left;
        if (left > 0 && sold > 0) {
            sweepRate = left / sold;
            sweepPool = sweepRate * sold;
            toBeneficiary = left - sweepPool;
        }
        beneficiaryOwed += toBeneficiary;
        emit StalledOut(epochId, refunded, sweepPool, toBeneficiary);
    }

    /// @notice After a stall close, or a last draw whose tiers filled short, claims this wallet's
    ///         share: sweepRate for every paid ticket it holds in a draw that resolved. Reverts
    ///         NothingToClaim if the sweep rate is zero (no sweep has happened, or the money to
    ///         share, in USDC units, is less than the number of resolved tickets), or if the
    ///         wallet holds no paid ticket in a resolved draw.
    function claimSweep() external nonReentrant {
        if (sweepRate == 0) revert NothingToClaim();
        Player storage p = players[msg.sender];
        if (p.sweepClaimed) revert AlreadyClaimed();
        uint256 count = p.tickets;
        // Tickets in the wallet's last epoch count only if that epoch resolved.
        if (p.lastEpoch != 0 && epochs[p.lastEpoch].status != Status.RESOLVED) count -= p.epochTickets;
        if (count == 0) revert NothingToClaim();
        p.sweepClaimed = true;
        uint256 amount = sweepRate * count;
        sweepPool -= amount;
        _pay(msg.sender, amount);
        emit SweepClaimed(msg.sender, amount);
    }

    /// @notice Sends the beneficiary what an ended game holds beyond what it owes to players and
    ///         the treasury. Anyone may call it; the destination is fixed.
    function claimResidue() external nonReentrant {
        if (phase != Phase.ENDED) revert WrongPhase();
        uint256 owedToOthers = _allocated() - beneficiaryOwed;
        uint256 held = USDC.balanceOf(address(this));
        uint256 amount = held > owedToOthers ? held - owedToOthers : 0;
        if (amount == 0) revert NothingToClaim();
        // A payment short of the debt leaves the rest owed, so the books keep reporting it.
        beneficiaryOwed = amount >= beneficiaryOwed ? 0 : beneficiaryOwed - amount;
        _pay(BENEFICIARY, amount);
        emit ResidueClaimed(amount);
    }

    // ── Views ─────────────────────────────────────────────────────────────────

    /// @notice A summary of epoch `id`. `ticketsSold` counts its free tickets too (freeTicketsIn).
    function epochInfo(uint256 id) external view returns (
        uint256 draw, Status status, uint256 slot, uint256 ticketsSold, uint256 price,
        uint256[3] memory perHead
    ) {
        Epoch storage e = epochs[id];
        return (e.draw, e.status, e.slot, e.tickets, e.price, e.perHead);
    }

    /// @notice Free tickets in epoch `id`: ranked, but not counted for sizing or winner numbers.
    function freeTicketsIn(uint256 id) external view returns (uint256) {
        return epochs[id].free;
    }

    /// @notice Tier lines of epoch `id`: for each tier, the bucket holding its last winner (the
    ///         maximum uint64 if the opened tickets ran out first) and the highest ticket id in
    ///         that bucket inside the line.
    function boundaries(uint256 id) external view returns (uint64[3] memory bucket, uint32[3] memory ticketId) {
        return (epochs[id].bBucket, epochs[id].bId);
    }

    /// @notice Tickets of epoch `id` whose pick is known: opened, or bought in the open.
    function revealedIn(uint256 id) external view returns (uint256) {
        return epochs[id].revealed;
    }

    /// @notice Opened tickets in `bucket` of epoch `id`.
    function bucketSize(uint256 id, uint256 bucket) external view returns (uint256) {
        return bucketCount[id][bucket];
    }

    /// @notice What the contract holds against what it owes, the pot included.
    function solvency() external view returns (uint256 held, uint256 owed, bool ok) {
        held = USDC.balanceOf(address(this));
        owed = _allocated();
        ok = held >= owed;
    }

    function _allocated() internal view returns (uint256) {
        return prizePot + treasuryBalance + treasuryEscrow + prizesOwed + refundsOwed
            + totalUnclaimed + sweepPool + beneficiaryOwed;
    }

    // ── Feeds ─────────────────────────────────────────────────────────────────

    /// @notice The price of `roundId` if it is a valid round, the first at or after `slot`, and
    ///         inside the aggregator's bounds; zero otherwise. A round whose firstness cannot be
    ///         proven counts only within PINNED_ROUND_TOLERANCE of the slot. A round from an
    ///         older phase of the proxy counts only if it was published before the next phase's
    ///         first round. The bounds are read from the aggregator behind the proxy
    ///         (_boundsSource) by low-level call (_readInt192).
    /// @dev    The bounds are those of the proxy's current aggregator, which across a feed upgrade
    ///         may not be the one that published `roundId`.
    function _readPinnedPrice(uint80 roundId, uint256 slot) internal view returns (uint256) {
        try PRICE_FEED.getRoundData(roundId) returns (
            uint80 rid, int256 answer, uint256, uint256 updatedAt, uint80
        ) {
            if (rid != roundId || answer <= 0 || updatedAt == 0) return 0;
            if (updatedAt > block.timestamp || updatedAt < slot) return 0;
            // OVERLAP. The proxy answers for every aggregator it has had, and an old one may go on
            // publishing after the switch. Once the next phase has published, an older phase's
            // later rounds do not count, so two aggregators running at once offer one round per
            // slot, not one each.
            uint256 nextStart = _nextPhaseStart(roundId);
            if (nextStart != 0 && updatedAt >= nextStart) return 0;
            // answeredInRound is not read. Chainlink marks it deprecated; an aggregator that
            // reported zero there would otherwise have every round refused for the life of the
            // game, and the slot and firstness checks already pin the round.
            // CIRCUIT BREAKER. An answer at or beyond the aggregator's bounds is refused. A bound
            // that cannot be read is skipped; a max of zero or below means no ceiling.
            address source = _boundsSource();
            (bool ok, int256 bound) = _readInt192(source, IAggregatorBounds.minAnswer.selector);
            if (ok && answer <= bound) return 0;
            (ok, bound) = _readInt192(source, IAggregatorBounds.maxAnswer.selector);
            if (ok && bound > 0 && answer >= bound) return 0;
            // FIRSTNESS. If the round before already satisfies the slot, this one is not first.
            bool provedFirst;
            if (roundId > 0) {
                try PRICE_FEED.getRoundData(roundId - 1) returns (uint80, int256, uint256, uint256 prevAt, uint80) {
                    if (prevAt != 0) {
                        if (prevAt >= slot) return 0;
                        provedFirst = true;
                    }
                } catch {}
            }
            // When the round before cannot be read (the first round of a proxy phase, where
            // roundId - 1 is not the previous round), firstness cannot be proven; a bounded window
            // limits the residual choice instead.
            if (!provedFirst && updatedAt > slot + PINNED_ROUND_TOLERANCE) return 0;
            return uint256(answer);
        } catch {
            return 0;
        }
    }

    /// @notice When the phase after `roundId`'s published its first round, or zero if that
    ///         phase has no first round to read.
    function _nextPhaseStart(uint80 roundId) internal view returns (uint256) {
        uint256 next = (uint256(roundId) >> 64) + 1;
        if (next > type(uint16).max) return 0;
        try PRICE_FEED.getRoundData(uint80((next << 64) | 1)) returns (
            uint80, int256, uint256, uint256 at, uint80
        ) {
            return at;
        } catch {
            return 0;
        }
    }

    /// @notice The aggregator behind PRICE_FEED, or PRICE_FEED itself when the call fails or
    ///         returns something that is not a contract address.
    function _boundsSource() internal view returns (address) {
        (bool ok, bytes memory ret) =
            address(PRICE_FEED).staticcall(abi.encodeWithSelector(IAggregatorProxy.aggregator.selector));
        if (ok && ret.length >= 32) {
            uint256 word = abi.decode(ret, (uint256));
            if (word <= type(uint160).max && address(uint160(word)).code.length > 0) {
                return address(uint160(word));
            }
        }
        return address(PRICE_FEED);
    }

    /// @notice Reads an int192 view; a missing function, a fallback that returns nothing or an
    ///         out-of-range word reads as absent.
    /// @dev    Kept as a low-level call on purpose: a try/catch does not catch a failure to decode
    ///         the return, so a malformed answer would revert the settle.
    function _readInt192(address target, bytes4 selector) internal view returns (bool, int256) {
        (bool ok, bytes memory ret) = target.staticcall(abi.encodeWithSelector(selector));
        if (!ok || ret.length < 32) return (false, 0);
        int256 v = abi.decode(ret, (int256));
        if (v != int256(int192(v))) return (false, 0);
        return (true, v);
    }

    /// @notice Reverts SequencerNotReady unless the sequencer feed reports up, and has for at
    ///         least SEQUENCER_GRACE. Skipped on a chain without one.
    function _checkSequencer() internal view {
        if (SEQUENCER_FEED == address(0)) return;
        try AggregatorV3Interface(SEQUENCER_FEED).latestRoundData()
            returns (uint80, int256 answer, uint256 startedAt, uint256, uint80)
        {
            if (answer != 0 || startedAt == 0 || startedAt > block.timestamp
                || block.timestamp - startedAt < SEQUENCER_GRACE) revert SequencerNotReady();
        } catch {
            revert SequencerNotReady();
        }
    }

    // ── Money movement ────────────────────────────────────────────────────────
    // The one place USDC moves. BullsTF holds plain USDC; a deployment that lends idle funds
    // would change these two functions and the balance reads in claimResidue and solvency.

    function _receive(address from, uint256 amount) internal {
        USDC.safeTransferFrom(from, address(this), amount);
    }

    function _pay(address to, uint256 amount) internal {
        USDC.safeTransfer(to, amount);
    }

    // ── Bits ──────────────────────────────────────────────────────────────────

    /// @notice The index of the highest set bit of `x`.
    /// @dev    Returns 0 for x = 0, the same as for bit 0; callers pass a nonzero word.
    function _msb(uint256 x) internal pure returns (uint256 r) {
        if (x >= 1 << 128) { x >>= 128; r += 128; }
        if (x >= 1 << 64) { x >>= 64; r += 64; }
        if (x >= 1 << 32) { x >>= 32; r += 32; }
        if (x >= 1 << 16) { x >>= 16; r += 16; }
        if (x >= 1 << 8) { x >>= 8; r += 8; }
        if (x >= 1 << 4) { x >>= 4; r += 4; }
        if (x >= 1 << 2) { x >>= 2; r += 2; }
        if (x >= 1 << 1) { r += 1; }
    }

    /// @notice The index of the lowest set bit of `x` (nonzero).
    function _lsb(uint256 x) internal pure returns (uint256) {
        // x & -x keeps only the lowest set bit.
        unchecked { return _msb(x & (0 - x)); }
    }
}
