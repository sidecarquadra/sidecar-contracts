// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {IQuadra, IERC20} from "./interfaces/IQuadra.sol";

/**
 * @title  SidecarVault
 * @notice The address SIDECAR's launcher hands its 80% fee share to, once, for good.
 *
 * @dev    THE WHOLE PROTOCOL IS WHAT IS MISSING FROM THIS FILE.
 *
 *         There is no owner, no admin, no pause, no upgrade, no proxy, no sweep, no rescue, no
 *         `approve`, and no way to call anything on any address other than the three fixed at
 *         construction. The stock that arrives here leaves by exactly one door — `redeem`, which
 *         always burns SIDECAR to open it — and by no other.
 *
 *         🔴 The irreversibility is not a promise, it is an absence. Quadra's
 *         `setCreatorRecipient(token, recipient)` may only be called by the recipient currently in
 *         force. Once the launcher points the share at this contract, THIS CONTRACT is the only
 *         address that could ever move it again — and nothing below calls that function. The
 *         destination is therefore fixed by the fact that no code exists to change it. Adding a
 *         single call to it would undo the only guarantee this contract makes.
 *
 *         🔴 Fees arrive in BOTH of the pool's currencies, not only the stock. A v4 pool pays its
 *         fee in whichever currency the swap paid in, so a buy leaves stock here and a sell leaves
 *         SIDECAR here. The SIDECAR that lands here is treated as already out of circulation —
 *         it is subtracted from the redemption denominator rather than quietly backing itself.
 */
contract SidecarVault {
    /// @dev Where burned SIDECAR goes. It is not a magic address; it is simply one nobody holds a
    ///      key to, and the balance there is public, so "burned" is a number anyone can read.
    address public constant DEAD = 0x000000000000000000000000000000000000dEaD;

    IQuadra public immutable FACTORY;

    /**
     * @notice The coin, and the stock its pool is priced in. Set ONCE by `bind`, never again.
     *
     * 🔴 These are storage rather than immutables so the vault can be deployed BEFORE the coin
     *    exists. That is not a loosening: `bind` is a latch, not a setter. There is no owner, no
     *    second call, and no way to reach it except through a coin whose fee share has ALREADY
     *    been pointed at this exact vault — which only the launcher can do, and only once.
     */
    IERC20 public COIN;
    IERC20 public QUOTE;

    /// @notice Every unit of QUOTE this vault has ever collected. Only goes up.
    uint256 public collectedQuote;
    /// @notice Every unit of QUOTE this vault has ever paid out to a burn. Only goes up.
    uint256 public redeemedQuote;
    /// @notice Every unit of COIN ever burned through `redeem`. Only goes up.
    uint256 public burnedCoin;

    event Pulled(uint256 quoteIn, uint256 coinIn);
    event Redeemed(address indexed who, uint256 coinBurned, uint256 quoteOut, uint256 circulating);

    /// 🔴 A guard, even though COIN is a plain ERC-20 minted by Quadra. `redeem` reads the balance
    ///    and the supply BEFORE it calls `transferFrom`, so a coin that called back into `redeem`
    ///    would divide by a denominator that had not yet shrunk and claim the same stock twice.
    ///    The contract is immutable; the assumption that the coin is well behaved is not worth
    ///    making for free when the fix is one slot.
    uint256 private _entered;

    event Bound(address indexed coin, address indexed quote);

    error Reentrant();
    error WrongLaunch();
    error NotBound();
    error AlreadyBound();
    error NotPointedHere();
    error ZeroAmount();
    error NothingBacking();
    error TransferFailed();

    /// @param factory Quadra's LaunchFactoryV3. The only address this vault will ever call.
    constructor(IQuadra factory) {
        FACTORY = factory;
    }

    /**
     * @notice Latch this vault onto the coin whose fee share has been handed to it.
     *
     * @dev    Permissionless, and it can only ever succeed once.
     *
     *         🔴 THIS IS WHY IT IS NOT A BACK DOOR. The only coin it will accept is one whose
     *         `creatorRecipient` is ALREADY this vault. Pointing a launch here is something only
     *         its current recipient can do, and doing it is itself irreversible. So a stranger
     *         cannot bind this vault to a coin of their choosing: they would first have to own
     *         the fee share of that launch and give it away to this contract.
     *
     *         🔴 And the quote is read off the launch record, never passed in, so the vault cannot
     *         end up collecting one asset and redeeming another.
     */
    function bind(address coin) external {
        if (address(COIN) != address(0)) revert AlreadyBound();
        IQuadra.Launch memory l = FACTORY.launches(coin);
        if (l.creator == address(0) || l.token != coin) revert WrongLaunch();
        if (l.creatorRecipient != address(this)) revert NotPointedHere();
        COIN = IERC20(coin);
        QUOTE = IERC20(l.quote);
        emit Bound(coin, l.quote);
    }

    /// @notice Whether the vault has found its coin yet.
    function bound() public view returns (bool) { return address(COIN) != address(0); }

    modifier onlyBound() {
        if (!bound()) revert NotBound();
        _;
    }

    /**
     * @notice Make Quadra pay out this launch's fees, and record what landed here.
     * @dev    Permissionless, because `collect` is permissionless on the factory and because a
     *         vault that only an operator can top up is a vault with an operator. Calling it when
     *         nothing has accrued is not an error; it is a no-op that costs the caller gas.
     *
     *         `owed` is drained too: the factory keeps a push that failed rather than reverting
     *         everyone else's payout, and the only way that balance ever moves is the recipient
     *         pulling it.
     */
    function pull() external onlyBound returns (uint256 quoteIn, uint256 coinIn) {
        uint256 quoteBefore = QUOTE.balanceOf(address(this));
        uint256 coinBefore = COIN.balanceOf(address(this));

        FACTORY.collect(address(COIN));

        if (FACTORY.owed(address(this), address(QUOTE)) != 0) FACTORY.withdraw(address(QUOTE));
        if (FACTORY.owed(address(this), address(COIN)) != 0) FACTORY.withdraw(address(COIN));

        // Measured against the balance, never against the factory's return value: this vault is
        // the recipient of a push, and what matters is what arrived, not what was announced.
        quoteIn = QUOTE.balanceOf(address(this)) - quoteBefore;
        coinIn = COIN.balanceOf(address(this)) - coinBefore;
        collectedQuote += quoteIn;
        emit Pulled(quoteIn, coinIn);
    }

    /**
     * @notice How much SIDECAR the redemption maths divides by.
     * @dev    Total supply, less what has been burned, less what this vault holds.
     *
     *         🔴 The pool's own balance IS counted. Most of the supply sits in the locked position
     *         at launch, and anyone can buy it; excluding it would let the first redeemer claim
     *         stock that is backing coins still on sale. Counting it means a redemption pays little
     *         early and more as the pool empties, which is the honest shape.
     */
    function circulating() public view onlyBound returns (uint256) {
        return COIN.totalSupply() - COIN.balanceOf(DEAD) - COIN.balanceOf(address(this));
    }

    /// @notice Units of QUOTE behind one whole COIN, at this instant.
    function backing() external view returns (uint256) {
        if (!bound()) return 0;
        uint256 c = circulating();
        if (c == 0) return 0;
        return (QUOTE.balanceOf(address(this)) * 1e18) / c;
    }

    /**
     * @notice Burn SIDECAR, take your share of the stock.
     * @dev    The only way QUOTE ever leaves this contract. It is not a sale: no price is quoted,
     *         no counterparty is found, and nothing is routed anywhere. Coin in, stock out, at
     *         whatever the pro rata happens to be.
     *
     *         The burn is a transfer to DEAD and it happens BEFORE the payout is sized, so a
     *         redeemer never divides by a supply that still includes their own coins.
     */
    function redeem(uint256 coinAmount) external onlyBound returns (uint256 quoteOut) {
        if (_entered == 1) revert Reentrant();
        _entered = 1;
        if (coinAmount == 0) revert ZeroAmount();

        uint256 held = QUOTE.balanceOf(address(this));
        if (held == 0) revert NothingBacking();

        // The denominator is read before anything moves.
        uint256 supply = circulating();
        if (supply == 0) revert NothingBacking();

        _pullCoin(msg.sender, coinAmount);
        _burn(coinAmount);

        // 🔴 Floored, so the vault can never pay out more than the share that was burned is worth.
        //    The dust from flooring stays behind and raises everyone else's backing by a hair,
        //    which is the only direction a rounding error is allowed to point here.
        quoteOut = (held * coinAmount) / supply;
        if (quoteOut == 0) revert ZeroAmount();

        redeemedQuote += quoteOut;
        burnedCoin += coinAmount;

        _send(QUOTE, msg.sender, quoteOut);
        emit Redeemed(msg.sender, coinAmount, quoteOut, supply);
        _entered = 0;
    }

    // ───────────────────────────────────────────────────────────── transfers
    //
    // 🔴 These accept a token that returns nothing and refuse one that returns false. A tokenized
    //    stock is an ordinary ERC-20 today, but the vault is immutable and the assumption is not
    //    worth making for free.

    function _pullCoin(address from, uint256 amount) private {
        (bool ok, bytes memory answer) = address(COIN).call(
            abi.encodeWithSelector(IERC20.transferFrom.selector, from, address(this), amount)
        );
        if (!ok || (answer.length != 0 && !abi.decode(answer, (bool)))) revert TransferFailed();
    }

    function _burn(uint256 amount) private {
        _send(COIN, DEAD, amount);
    }

    function _send(IERC20 token, address to, uint256 amount) private {
        (bool ok, bytes memory answer) = address(token).call(
            abi.encodeWithSelector(IERC20.transfer.selector, to, amount)
        );
        if (!ok || (answer.length != 0 && !abi.decode(answer, (bool)))) revert TransferFailed();
    }
}
