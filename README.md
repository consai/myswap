# NodeSwap Contract Documentation

## Overview

NodeSwap is a decentralized AMM (Automated Market Maker) protocol inspired by Uniswap V3, built on Ethereum using Solidity ^0.8.28. It provides concentrated liquidity, fee collection, and token swapping functionality with customizable price ranges.

## Architecture

The protocol consists of four main contracts:

1. **Pool.sol** - Core liquidity pool contract
2. **PoolFactory.sol** - Factory for creating and managing pools
3. **PoolManager.sol** - Manager contract extending factory with pool query functionality
4. **PositionManager.sol** - Position management contract (skeleton, under development)

---

## Contract Details

### 1. Pool Contract

**Purpose**: Core liquidity pool implementing concentrated liquidity mechanics with customizable price ranges.

**Key Features**:
- Tick-based price range system (tickLower, tickUpper)
- Fee tracking and distribution
- Liquidity provision and removal
- Token swapping with slippage protection
- Position-based fee accumulation

[Contract Call Relationship Diagram](CONTRACT_FLOW_DIAGRAM.md)
 