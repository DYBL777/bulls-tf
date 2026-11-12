// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

contract MockUSDC {
    string public name = "USD Coin";
    uint8 public decimals = 6;
    mapping(address => uint256) public balanceOf;
    mapping(address => mapping(address => uint256)) public allowance;

    function mint(address to, uint256 a) external { balanceOf[to] += a; }
    /// @dev Money leaving without the holder's say, as a token issuer's seizure would.
    function burn(address from, uint256 a) external { balanceOf[from] -= a; }
    function approve(address s, uint256 a) external returns (bool) { allowance[msg.sender][s] = a; return true; }
    function transfer(address to, uint256 a) external returns (bool) {
        balanceOf[msg.sender] -= a;
        balanceOf[to] += a;
        return true;
    }
    function transferFrom(address f, address t, uint256 a) external returns (bool) {
        if (allowance[f][msg.sender] != type(uint256).max) allowance[f][msg.sender] -= a;
        balanceOf[f] -= a;
        balanceOf[t] += a;
        return true;
    }
}

/**
 * @notice A Chainlink price feed stand-in. Round ids pack the phase in the top 16 bits and the
 *         aggregator round in the low 64, as a real proxy's do, so `roundId - 1` across a phase
 *         change is not the previous round. It has no `aggregator()`, so BullsTF reads the answer
 *         bounds from it directly; MockProxy below is the path through a proxy. A round that does
 *         not exist reverts, as a real aggregator does, unless `missingReturnsZeros` is set.
 */
contract MockFeed {
    struct Round { int256 answer; uint256 startedAt; uint256 updatedAt; uint80 answeredInRound; bool exists; }

    uint8 public decimals = 8;
    string public description;
    uint16 public phaseId = 1;
    uint64 public aggRound;
    uint80 public latestId;
    mapping(uint80 => Round) internal rounds;

    bool public hasBounds;
    int192 internal minA;
    int192 internal maxA;
    bool public missingReturnsZeros;
    bool public reverts;

    constructor(string memory desc) { description = desc; }

    function idFor(uint16 phase, uint64 agg) public pure returns (uint80) {
        return uint80((uint256(phase) << 64) | agg);
    }

    /// @notice Publishes a round at `updatedAt` and returns its id.
    function push(int256 answer, uint256 updatedAt) public returns (uint80 id) {
        aggRound++;
        id = idFor(phaseId, aggRound);
        rounds[id] = Round({
            answer: answer, startedAt: updatedAt, updatedAt: updatedAt, answeredInRound: id, exists: true
        });
        latestId = id;
    }

    /// @notice Starts a new phase, as a proxy does when its aggregator is replaced.
    function newPhase() external { phaseId++; aggRound = 0; }

    /// @notice Writes a round with every field chosen by the test.
    function setRaw(uint80 id, int256 answer, uint256 updatedAt, uint80 answeredInRound) external {
        rounds[id] = Round({
            answer: answer, startedAt: updatedAt, updatedAt: updatedAt, answeredInRound: answeredInRound, exists: true
        });
    }

    function setBounds(int192 mn, int192 mx) external { hasBounds = true; minA = mn; maxA = mx; }
    function setMissingReturnsZeros(bool v) external { missingReturnsZeros = v; }
    function setReverts(bool v) external { reverts = v; }

    function getRoundData(uint80 id) public view returns (uint80, int256, uint256, uint256, uint80) {
        require(!reverts, "MockFeed: unreadable");
        Round memory r = rounds[id];
        if (!r.exists) {
            require(missingReturnsZeros, "No data present");
            return (id, 0, 0, 0, 0);
        }
        return (id, r.answer, r.startedAt, r.updatedAt, r.answeredInRound);
    }

    function latestRoundData() external view returns (uint80, int256, uint256, uint256, uint80) {
        return getRoundData(latestId);
    }

    function minAnswer() external view returns (int192) { require(hasBounds); return minA; }
    function maxAnswer() external view returns (int192) { require(hasBounds); return maxA; }
}

/**
 * @notice A Chainlink proxy in front of a MockFeed. Like EACAggregatorProxy it forwards the round
 *         reads and exposes `aggregator()`, but has no minAnswer or maxAnswer of its own. What
 *         `aggregator()` returns can be set to a raw word, to nothing, or to a revert.
 */
contract MockProxy {
    MockFeed public immutable INNER;
    uint256 internal aggWord;
    uint8 internal aggMode;                       // 0 word, 1 empty return, 2 revert

    constructor(MockFeed f) { INNER = f; aggWord = uint256(uint160(address(f))); }

    function setAggregatorWord(uint256 w) external { aggWord = w; aggMode = 0; }
    function setAggregatorEmpty() external { aggMode = 1; }
    function setAggregatorReverts() external { aggMode = 2; }

    function aggregator() external view returns (address) {
        uint8 mode = aggMode;
        uint256 w = aggWord;
        require(mode != 2, "MockProxy: no aggregator");
        assembly {
            if eq(mode, 1) { return(0, 0) }
            mstore(0, w)
            return(0, 32)
        }
    }

    /// @dev A real proxy has no bounds; these let a test see which address the bounds came from.
    bool internal ownBounds;
    int192 internal ownMin;
    int192 internal ownMax;
    function setOwnBounds(int192 mn, int192 mx) external { ownBounds = true; ownMin = mn; ownMax = mx; }
    function minAnswer() external view returns (int192) { require(ownBounds); return ownMin; }
    function maxAnswer() external view returns (int192) { require(ownBounds); return ownMax; }

    function decimals() external view returns (uint8) { return INNER.decimals(); }
    function description() external view returns (string memory) { return INNER.description(); }
    function getRoundData(uint80 id) external view returns (uint80, int256, uint256, uint256, uint80) {
        return INNER.getRoundData(id);
    }
    function latestRoundData() external view returns (uint80, int256, uint256, uint256, uint80) {
        return INNER.latestRoundData();
    }
}

/// @notice An aggregator whose minAnswer and maxAnswer return raw words, or nothing at all.
contract RawBounds {
    uint256 internal minWord;
    uint256 internal maxWord;
    bool internal empty;

    function set(uint256 mn, uint256 mx) external { minWord = mn; maxWord = mx; empty = false; }
    function setEmpty() external { empty = true; }

    function minAnswer() external view returns (int192) { _ret(minWord); }
    function maxAnswer() external view returns (int192) { _ret(maxWord); }

    function _ret(uint256 w) internal view {
        bool e = empty;
        assembly {
            if e { return(0, 0) }
            mstore(0, w)
            return(0, 32)
        }
    }
}

/// @notice Sequencer uptime feed. Answer 0 is up, 1 is down.
contract MockSequencer {
    int256 public answer;
    uint256 public startedAt = 1;
    bool public reverts;

    function setUp(uint256 since) external { answer = 0; startedAt = since; }
    function setDown() external { answer = 1; startedAt = 1; }
    function setRaw(int256 a, uint256 s) external { answer = a; startedAt = s; }
    function setReverts(bool v) external { reverts = v; }

    function latestRoundData() external view returns (uint80, int256, uint256, uint256, uint80) {
        require(!reverts, "MockSequencer: unreadable");
        return (1, answer, startedAt, startedAt, 1);
    }
}
