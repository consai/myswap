// SPDX-License-Identifier: UNLICENSED
pragma solidity ^0.8.28;

import "./Pool.sol";

contract PoolFactory {
    event PoolCreated(
        address indexed token0,
        address indexed token1,
        address pool,
        int24 fee,
        int24 tickLower,
        int24 tickUpper
    );

    mapping(address => mapping(address => address[])) public pools;
    

    function sortTokens(address tokenA, address tokenB) internal pure returns (address, address) {
        return tokenA < tokenB ? (tokenA, tokenB) : (tokenB, tokenA);
    }

    function getPool(address tokenA, address tokenB, uint32 index) public view returns (address) {
        require(tokenA != tokenB, "Identical addresses");
        require(tokenA != address(0) && tokenB != address(0), "Zero address");

        (address token0, address token1) = sortTokens(tokenA, tokenB);
        return pools[token0][token1][index];
    }

    function CreatePool(
        address tokenA,
        address tokenB,
        int24 tickLower,
        int24 tickUpper,
        int24 fee
        ) public returns (address) {
        require(tokenA != tokenB, "Identical addresses");
        require(tokenA != address(0) && tokenB != address(0), "Zero address");

        (address token0, address token1) = sortTokens(tokenA, tokenB);

        address[] memory existingPools = pools[token0][token1];

        for (uint i = 0; i < existingPools.length; i++) {
            Pool poolInstance = Pool(existingPools[i]);
            if (poolInstance.tickLower() == tickLower 
                && poolInstance.tickUpper() == tickUpper 
                && poolInstance.fee() == fee) {
                // Pool with same parameters already exists, return existing pool address
                return existingPools[i];
            }
        }

        bytes32 salt = keccak256(
            abi.encodePacked(
                token0,
                token1,
                tickLower,
                tickUpper,
                fee
            )
        );
        Pool newPool = new Pool{salt: salt}();
        newPool.initialize(
            token0,
            token1,
            uint32(existingPools.length),
            fee,
            tickLower,
            tickUpper,
            0, // Initial tick set to 0
            0  // Initial sqrtPriceX96 set to 0
        );
        

        pools[token0][token1].push(address(newPool));

        emit PoolCreated(
            token0,
            token1,
            address(newPool),
            fee,
            tickLower,
            tickUpper
        );

        return address(newPool);
    }
}