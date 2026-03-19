// SPDX-License-Identifier: UNLICENSED
pragma solidity ^0.8.28;

import "./PositionManager.sol";
import "@uniswap/v3-core/contracts/libraries/TickMath.sol";
import "@uniswap/v3-core/contracts/libraries/SqrtPriceMath.sol";
import "@uniswap/v3-core/contracts/libraries/FullMath.sol";
import "@uniswap/v3-core/contracts/libraries/FixedPoint128.sol";
import "@uniswap/v3-core/contracts/libraries/LiquidityMath.sol";
import "@uniswap/v3-core/contracts/interfaces/IERC20.sol";

import "@openzeppelin/contracts/utils/TransferHelper.sol";


contract Pool {
    bool public initialized;

    address public token0;
    address public token1;
    uint32 public index;
    int24 public fee;
    int24 public tickLower;
    int24 public tickUpper;
    int24 public tick;
    uint160 public sqrtPriceX96;
    uint128 public liquidity;

    uint256 public feeGrowthGlobal0X128;
    uint256 public feeGrowthGlobal1X128;
    struct Position {
        // Liquidity owned by this position
        uint128 liquidity;
        // Amount of token0 that can be withdrawn
        uint128 tokensOwed0;
        // Amount of token1 that can be withdrawn
        uint128 tokensOwed1;

        // Last feeGrowthGlobal0X128 when fee was withdrawn
        uint256 feeGrowthInside0LastX128;
        // Last feeGrowthGlobal1X128 when fee was withdrawn
        uint256 feeGrowthInside1LastX128;
    }

    mapping(address => Position) public balances;

    function initialize(
        address _token0,
        address _token1,
        uint32 _index,
        int24 _fee,
        int24 _tickLower,
        int24 _tickUpper,
        int24 _tick,
        uint160 _sqrtPriceX96
    ) public {
        require(!initialized, "Pool: already initialized");
        initialized = true;

        token0 = _token0;
        token1 = _token1;
        index = _index;
        fee = _fee;
        tickLower = _tickLower;
        tickUpper = _tickUpper;
        tick = _tick;
        sqrtPriceX96 = _sqrtPriceX96;
        liquidity = 0;

        tick = TickMath.getTickAtSqrtPrice(_sqrtPriceX96);
        require(
            tick >= tickLower && tick < tickUpper,
            "sqrtPriceX96 should be within the range of [tickLower, tickUpper)"
        );

        // Initialize Pool's sqrtPriceX96
        sqrtPriceX96 = _sqrtPriceX96;        
    }  
    
    struct ModifyPositionParams {
        address owner;
        uint128 liquidityDelta;
    }

    function _modifyPosition(
        ModifyPositionParams memory params
        ) 
        private 
        returns (int256 amount0, int256 amount1){
        
        amount0 = SqrtPriceMath.getAmount0Delta(
            sqrtPriceX96,
            TickMath.getSqrtRatioAtTick(tickUpper),
            params.liquidityDelta,
        );

        amount1 = SqrtPriceMath.getAmount1Delta(
            TickMath.getSqrtRatioAtTick(tickLower),
            sqrtPriceX96,
            params.liquidityDelta,
        );
        // Update user's position information
        Position storage position = balances[params.owner];

        // Calculate fees
        uint128 tokensOwed0 = uint128(
            FullMath.mulDiv(
                position.liquidity,
                feeGrowthGlobal0X128 - position.feeGrowthInside0LastX128,
                FixedPoint128.Q128
            )
        );

        uint128 tokensOwed1 = uint128(
            FullMath.mulDiv(
                feeGrowthGlobal1X128 - position.feeGrowthInside1LastX128,
                position.liquidity,
                FixedPoint128.Q128
            )
        );
        
        // Update fee withdrawal records, sync to the latest feeGrowthGlobal0X128, representing all fees have been withdrawn
        position.feeGrowthInside0LastX128 = feeGrowthGlobal0X128;
        position.feeGrowthInside1LastX128 = feeGrowthGlobal1X128;
        // Accumulate withdrawable fees
        if (tokensOwed0 >0 || tokensOwed1 >0){
            position.tokensOwed0 += tokensOwed0;
            position.tokensOwed1 += tokensOwed1;
        }

        // Modify liquidity
        liquidity = LiquidityMath.addDelta(liquidity, params.liquidityDelta);
         position.liquidity = LiquidityMath.addDelta(
            position.liquidity,
            params.liquidityDelta
        );

    }

    function balance0() public view returns (uint256) {
        (bool success, bytes memory data) = token0.staticcall(
            abi.encodeWithSelector(IERC20.balanceOf.selector, address(this))
        );
        require(success && data.length >= 32);
        return abi.decode(data, (uint256));
        // // Calculate token0 balance in the pool
        // return IERC20(token0).balanceOf(address(this));
    }

    function balance1() public view returns (uint256) {
        // Calculate token1 balance in the pool
        return IERC20(token1).balanceOf(address(this));
    }

    /**
    * Mint liquidity
    * @param recipient User address that receives liquidity
    * @param amount Amount of liquidity to add
     */
    function mint(
        address recipient,
        uint128 amount,
        bytes calldata data
    ) external returns (uint256 amount0, uint256 amount1) {
        require(amount > 0, "Amount must be greater than 0");
        ModifyPositionParams memory params = ModifyPositionParams({
            owner: recipient,
            liquidityDelta: int128(amount)
        });

        (amount0, amount1) = _modifyPosition(params);

        uint256 balance0Before;
        uint256 balance1Before;
        if (amount0 > 0) {
            balance0Before = balance0();
        }
        if (amount1 > 0) {
            balance1Before = balance1();
        }

        IMintCallback(msg.sender).mintCallback(
            amount0,
            amount1,
            data
        );
        if (amount0 > 0) {
            require(balance0() >= balance0Before + amount0, "Insufficient token0");
        }   
        if (amount1 > 0) {
            require(balance1() >= balance1Before + amount1, "Insufficient token1");
        }
        emit Mint(
            msg.sender,
            recipient,
            amount,
            amount0,
            amount1
        );
    }

    // Collect fees
    function collect(
        address recipient,
        uint128 amount0Requested,
        uint128 amount1Requested
    ) external returns (uint128 amount0, uint128 amount1) {
        // Read user's position information
        Position storage position = positions[msg.sender];

        // Calculate actual withdrawable amount
        amount0 = amount0Requested > position.tokensOwed0
            ? position.tokensOwed0
            : amount0Requested;
        amount1 = amount1Requested > position.tokensOwed1
            ? position.tokensOwed1
            : amount1Requested;

        if (amount0 > 0) {
            position.tokensOwed0 -= amount0;
            TransferHelper.safeTransfer(token0, recipient, amount0);
        }
        if (amount1 > 0) {
            position.tokensOwed1 -= amount1;
            TransferHelper.safeTransfer(token1, recipient, amount1);
        }

        emit Collect(
            msg.sender,
            recipient,
            amount0,
            amount1
        );
    }

    // Burn liquidity
    function burn(
        uint128 amount
    ) external returns (uint256 amount0, uint256 amount1) {
        require(amount > 0, "Amount must be greater than 0");

        ModifyPositionParams memory params = ModifyPositionParams({
            owner: msg.sender,
            liquidityDelta: -int128(amount)
        });

        (int256 amount0Int, int256 amount1Int) = _modifyPosition(params);

        amount0 = uint256(-amount0Int);
        amount1 = uint256(-amount1Int);

        if (amount0 > 0|| amount1 > 0) {
            (
                positions[msg.sender].tokensOwed0,
                positions[msg.sender].tokensOwed1
            )=(
                positions[msg.sender].tokensOwed0 + uint128(amount0),
                positions[msg.sender].tokensOwed1 + uint128(amount1)
            );
         
        }
        emit Burn(
            msg.sender,
            amount,
            amount0,
            amount1
        );
    }

        // Temporary variables for swap
    struct SwapState {
        // Remaining amount in swap, positive means more tokens need to be input, negative means more tokens need to be output
        int256 amountSpecifiedRemaining;
        // Calculated amount in swap, positive means tokens have been input, negative means tokens have been output
        int256 amountCalculated;
        // Current sqrtPriceX96
        uint160 sqrtPriceX96;
        // Current feeGrowthGlobalX128
        uint256 feeGrowthGlobalX128;
        // Amount of token0 transferred by user in this swap
        uint256 amountIn;
        // Amount of token1 transferred out to user in this swap
        uint256 amountOut;
        // Fee in this swap, if zeroForOne is true, user transfers in token0, unit is token0 amount, otherwise it's token1 amount
        uint256 feeAmount;
    }

    // Swap function
    function swap(
        address recipient, // User address receiving swapped tokens
        bool zeroForOne, // Swap direction, true means swap token0 for token1, false means swap token1 for token0
        int256 amountSpecified, // User specified swap amount, positive means input amount, negative means output amount
        uint160 sqrtPriceLimitX96, // Price limit to prevent excessive slippage
        bytes calldata data // Data needed for callback function
    ) external override returns (int256 amount0, int256 amount1) {
        require(amountSpecified != 0, "AS");

        // zeroForOne: true if swapping token0 for token1, false if swapping token1 for token0
        // Check if current price meets swap conditions
        require(
            zeroForOne
                ? sqrtPriceLimitX96 < sqrtPriceX96 &&
                    sqrtPriceLimitX96 > TickMath.MIN_SQRT_PRICE
                : sqrtPriceLimitX96 > sqrtPriceX96 &&
                    sqrtPriceLimitX96 < TickMath.MAX_SQRT_PRICE,
            "SPL"
        );

        // amountSpecified > 0 means user specified token0 amount, < 0 means user specified token1 amount
        bool exactInput = amountSpecified > 0;

        SwapState memory state = SwapState({
            amountSpecifiedRemaining: amountSpecified,
            amountCalculated: 0,
            sqrtPriceX96: sqrtPriceX96,
            feeGrowthGlobalX128: zeroForOne
                ? feeGrowthGlobal0X128
                : feeGrowthGlobal1X128,
            amountIn: 0,
            amountOut: 0,
            feeAmount: 0
        });

        // Calculate swap limits based on tick prices
        uint160 sqrtPriceX96Lower = TickMath.getSqrtPriceAtTick(tickLower);
        uint160 sqrtPriceX96Upper = TickMath.getSqrtPriceAtTick(tickUpper);
        // Calculate user's swap price limit, if zeroForOne is true, user swaps in token0, will lower token0 price (pool price), so limit minimum price to not exceed sqrtPriceX96Lower
        uint160 sqrtPriceX96PoolLimit = zeroForOne
            ? sqrtPriceX96Lower
            : sqrtPriceX96Upper;

        // Calculate specific swap values
        (
            state.sqrtPriceX96,
            state.amountIn,
            state.amountOut,
            state.feeAmount
        ) = SwapMath.computeSwapStep(
            sqrtPriceX96,
            (
                zeroForOne
                    ? sqrtPriceX96PoolLimit < sqrtPriceLimitX96
                    : sqrtPriceX96PoolLimit > sqrtPriceLimitX96
            )
                ? sqrtPriceLimitX96
                : sqrtPriceX96PoolLimit,
            liquidity,
            amountSpecified,
            fee
        );

        // Update new price
        sqrtPriceX96 = state.sqrtPriceX96;
        tick = TickMath.getTickAtSqrtPrice(state.sqrtPriceX96);

        // Calculate fees
        state.feeGrowthGlobalX128 += FullMath.mulDiv(
            state.feeAmount,
            FixedPoint128.Q128,
            liquidity
        );

        // Update fee related information
        if (zeroForOne) {
            feeGrowthGlobal0X128 = state.feeGrowthGlobalX128;
        } else {
            feeGrowthGlobal1X128 = state.feeGrowthGlobalX128;
        }

        // Calculate user's token0 and token1 amounts after swap
        if (exactInput) {
            state.amountSpecifiedRemaining -= (state.amountIn + state.feeAmount)
                .toInt256();
            state.amountCalculated = state.amountCalculated.sub(
                state.amountOut.toInt256()
            );
        } else {
            state.amountSpecifiedRemaining += state.amountOut.toInt256();
            state.amountCalculated = state.amountCalculated.add(
                (state.amountIn + state.feeAmount).toInt256()
            );
        }

        (amount0, amount1) = zeroForOne == exactInput
            ? (
                amountSpecified - state.amountSpecifiedRemaining,
                state.amountCalculated
            )
            : (
                state.amountCalculated,
                amountSpecified - state.amountSpecifiedRemaining
            );

        if (zeroForOne) {
            // Need to transfer token to Pool in callback
            uint256 balance0Before = balance0();
            ISwapCallback(msg.sender).swapCallback(amount0, amount1, data);
            require(balance0Before.add(uint256(amount0)) <= balance0(), "IIA");

            // Transfer token to user
            if (amount1 < 0)
                TransferHelper.safeTransfer(
                    token1,
                    recipient,
                    uint256(-amount1)
                );
        } else {
            // Need to transfer token to Pool in callback
            uint256 balance1Before = balance1();
            ISwapCallback(msg.sender).swapCallback(amount0, amount1, data);
            require(balance1Before.add(uint256(amount1)) <= balance1(), "IIA");

            // Transfer token to user
            if (amount0 < 0)
                TransferHelper.safeTransfer(
                    token0,
                    recipient,
                    uint256(-amount0)
                );
        }

        emit Swap(
            msg.sender,
            recipient,
            amount0,
            amount1,
            sqrtPriceX96,
            liquidity,
            tick
        );
    }
}   