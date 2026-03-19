// SPDX-License-Identifier: UNLICENSED
pragma solidity ^0.8.28;

import "./Pool.sol";
import "./PoolFactory.sol";

contract PoolManager is PoolFactory {
    struct Pair {
        address token0;
        address token1;
    }
    
    Pair[] public pairs;
    // tokenA => tokenB => pool
    struct PoolInfo {
        address pool;
        address token0;
        address token1;
        uint32 index;
        uint24 fee;
        uint8 feeProtocol;
        int24 tickLower;
        int24 tickUpper;
        int24 tick;
        uint160 sqrtPriceX96;
        uint128 liquidity;
    }
    function GetALLPools() external view returns (PoolInfo[] memory) {
        uint256 length = 0;
        for (uint i = 0; i < pairs.length; i++) {
            length += uint256(pools[pairs[i].token0][pairs[i].token1].length);
        }
        PoolInfo[] memory allPools = new PoolInfo[](length);
        uint256 index = 0;
        for (uint i = 0; i < pairs.length; i++) {
            address[] memory poolAddresses = pools[pairs[i].token0][pairs[i].token1];
            for (uint j = 0; j < poolAddresses.length; j++) {
                allPools[index] = PoolInfo({
                    pool : poolAddresses[j],
                    token0: pairs[i].token0,
                    token1: pairs[i].token1,
                    index: Pool(poolAddresses[j]).index(),
                    fee: uint24(Pool(poolAddresses[j]).fee()),
                    feeProtocol: 0, // feeProtocol not defined in Pool contract
                    tickLower: Pool(poolAddresses[j]).tickLower(),
                    tickUpper: Pool(poolAddresses[j]).tickUpper(),
                    tick: Pool(poolAddresses[j]).tick(),
                    sqrtPriceX96: Pool(poolAddresses[j]).sqrtPriceX96(),
                    liquidity: Pool(poolAddresses[j]).liquidity()
                });
                    
                index++;
            }
        }
        return allPools;
    }

    function createAndInitializePoolIfNecessary(
        address tokenA,
        address tokenB,
        int24 tickLower,
        int24 tickUpper,
        int24 fee,
        int24 tick,
        uint160 sqrtPriceX96
    ) external returns (address pool) {
        pool = CreatePool(tokenA, tokenB, tickLower, tickUpper, fee);
        Pool poolInstance = Pool(pool);
        if (poolInstance.initialized() == false) {
            poolInstance.initialize(
                tokenA < tokenB ? tokenA : tokenB,
                tokenA < tokenB ? tokenB : tokenA,
                uint32(pools[tokenA < tokenB ? tokenA : tokenB][tokenA < tokenB ? tokenB : tokenA].length - 1),
                fee,
                tickLower,
                tickUpper,
                tick,
                sqrtPriceX96
            );
            if (poolInstance.index() == 0) {
                pairs.push( Pair({token0: poolInstance.token0(), token1: poolInstance.token1()}));
            }      
        }
    }
}