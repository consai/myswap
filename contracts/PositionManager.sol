// SPDX-License-Identifier: UNLICENSED
pragma solidity ^0.8.28;

// Liquidity management contract
import "./PoolFactory.sol";
import "./PoolManager.sol";

contract PositionManager  {
    struct PositionInfo {
        address owner;
        address token0;
        address token1;
        uint32 index;
        int24 tickLower;
        int24 tickUpper;
        
        uint256 tokensOwed0;
        uint256 tokensOwed1;        
    }

    PoolManager public poolManager;


    mapping(uint256 => PositionInfo) public positions;
}
