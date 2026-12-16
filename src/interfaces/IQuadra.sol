// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

/// @notice The part of Quadra's `LaunchFactoryV3` this protocol depends on.
/// @dev    Taken from the verified source at 0x006da367654a487bb277fe25ff54f0fe0f741377 on Base,
///         not from a description of it. Three facts matter here and all three were read there:
///         `collect` is permissionless and PUSHES the launcher's share, the share is 8000 bps in
///         BOTH of the pool's currencies, and `setCreatorRecipient` may only ever be called by the
///         recipient currently in force.
interface IQuadra {
    struct Launch {
        address creator;
        address creatorRecipient;
        address quote;
        address token;
        uint24 fee;
        int24 tickSpacing;
        address hooks;
    }

    /// @notice Collects the pool's fees and pays them out in the same transaction.
    function collect(address token) external returns (uint256 amount0, uint256 amount1);

    /// @notice What a push could not deliver, waiting to be pulled.
    function owed(address account, address currency) external view returns (uint256);

    /// @notice Pulls what `owed` holds for `msg.sender`.
    function withdraw(address currency) external;

    function launches(address token) external view returns (Launch memory);

    function CREATOR_SHARE_BPS() external view returns (uint16);
}

interface IERC20 {
    function totalSupply() external view returns (uint256);
    function balanceOf(address) external view returns (uint256);
    function transfer(address, uint256) external returns (bool);
    function transferFrom(address, address, uint256) external returns (bool);
}
