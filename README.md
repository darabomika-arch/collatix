
## Overview

Collatix is a decentralized NFT collateral auction system built on Stacks blockchain using Clarity smart contracts. The platform allows users to use their NFTs as collateral for loans and automatically liquidates defaulted positions through a fair auction mechanism.

## System Architecture

The system consists of two main smart contracts:

### 1. Collateral Manager (`collateral-manager.clar`)
- **Loan Management**: Create and track NFT-backed loans
- **Collateral Tracking**: Monitor collateral positions and health
- **Default Detection**: Automatically identify defaulted loans
- **Liquidation Triggers**: Initiate auction process for defaulted positions

### 2. Auction House (`auction-house.clar`)
- **Auction Creation**: Set up auctions for liquidated NFTs
- **Bidding System**: Handle competitive bidding process
- **Settlement**: Transfer NFTs to winning bidders and distribute proceeds
- **Time Management**: Handle auction duration and finalization

## Core Features

### Loan Creation
- Users can deposit NFTs as collateral
- System calculates loan-to-value ratio
- Issues loans in STX tokens
- Tracks repayment schedules

### Collateral Management
- Real-time monitoring of collateral health
- Automated default detection based on payment schedules
- Grace periods for loan repayment
- Collateral release upon full repayment

### Auction Mechanism
- Automatic liquidation initiation for defaulted loans
- Fair market-based pricing through competitive bidding
- Minimum bid requirements to protect borrower equity
- Time-bound auctions with automatic settlement

### Security Features
- Principal-based access control
- State validation for all operations
- Protection against double-spending
- Overflow/underflow protection for arithmetic operations

## Contract Functions

### Collateral Manager
- `create-loan`: Deposit NFT collateral and receive loan
- `repay-loan`: Make payments toward loan balance
- `check-default`: Verify if a loan is in default
- `liquidate-collateral`: Trigger liquidation for defaulted loans
- `get-loan-info`: Retrieve loan details and status

### Auction House
- `create-auction`: Initialize auction for liquidated NFT
- `place-bid`: Submit competitive bids
- `finalize-auction`: Complete auction and transfer assets
- `get-auction-info`: Retrieve current auction status
- `cancel-auction`: Admin function for emergency cancellation

## Usage Example

1. **Create Loan**: User deposits NFT and receives STX loan
2. **Monitor Position**: System tracks payment schedule and collateral health
3. **Default Detection**: If payments missed, loan marked for liquidation
4. **Auction Creation**: Defaulted NFT automatically listed for auction
5. **Bidding Process**: Market participants compete for the NFT
6. **Settlement**: Winning bidder receives NFT, proceeds distributed

## Technical Specifications

- **Blockchain**: Stacks
- **Language**: Clarity
- **Token Standard**: Compatible with SIP-009 NFTs
- **Payment Token**: STX (native Stacks token)
- **Auction Duration**: Configurable (default 7 days)
- **Minimum Bid Increment**: 5% of current highest bid

## Installation & Development

```bash
# Clone repository
git clone [repository-url]
cd collatix

# Install dependencies
npm install

# Check contract syntax
clarinet check

# Run tests
clarinet test

# Deploy to testnet
clarinet publish --testnet
```

## Security Considerations

- All NFT transfers are atomic to prevent loss
- Arithmetic operations include overflow protection
- Access controls prevent unauthorized operations
- Time-based validations prevent manipulation
- Emergency pause functionality for critical issues

## Liquidation Process

1. **Default Detection**: Automated monitoring identifies missed payments
2. **Grace Period**: 72-hour window for borrowers to cure default
3. **Auction Initiation**: NFT automatically listed with starting bid
4. **Competitive Bidding**: 7-day auction period for maximum price discovery
5. **Settlement**: Automatic transfer and proceeds distribution

## Risk Management

- Loan-to-value ratios capped at 60% of estimated NFT value
- Regular collateral health monitoring
- Market-based liquidation ensures fair pricing
- Emergency pause functionality for system protection

## Future Enhancements

- Multi-NFT collateral bundles
- Cross-chain compatibility
- Advanced pricing oracles
- Automated market making
- Insurance mechanisms

## License

MIT License - see LICENSE file for details

## Contact

For questions, support, or contributions, please refer to the project documentation or submit issues through the appropriate channels.
