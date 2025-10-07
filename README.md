# 🏛️ Dispute Resolution Contract

> ⚖️ A decentralized arbitration system built on Stacks blockchain using Clarity smart contracts

## 🌟 Overview

The Dispute Resolution Contract enables secure, transparent dispute resolution between parties with professional arbiters. Perfect for learning arbitration logic and building decentralized justice systems.

## ✨ Core Features

- 📝 **Create Disputes** - Initiate disputes with automatic escrow
- 🧑‍⚖️ **Arbiter System** - Registered arbiters with reputation scoring
- 🗂️ **Evidence Submission** - Submit and track evidence on-chain
- 💰 **Automatic Escrow** - Secure fund holding during disputes
- 🏆 **Resolution Mechanism** - Fair arbitration with automated payouts
- 📊 **Reputation System** - Track arbiter performance and success rates

## 🚀 Quick Start

### Prerequisites
- [Clarinet](https://github.com/hirosystems/clarinet) installed
- Stacks wallet or CLI

### Installation
1. Clone the repository
2. Navigate to project directory
3. Run `clarinet console` to interact with the contract

## 📖 Usage Guide

### 🧑‍⚖️ For Arbiters

**Register as an Arbiter:**
```clarity
(contract-call? .dispute-resolution-contract register-arbiter u500)
```
*Sets fee rate to 5% (500 basis points)*

### 👨‍💼 For Dispute Creators

**Create a New Dispute:**
```clarity
(contract-call? .dispute-resolution-contract create-dispute 
  'ST2DEFENDANT-ADDRESS
  'ST3ARBITER-ADDRESS
  u5000000
  u"Payment not received for services rendered")
```

**Submit Evidence:**
```clarity
(contract-call? .dispute-resolution-contract submit-evidence 
  u1
  u"Invoice #12345 shows payment due on 2024-01-15")
```

**Cancel Dispute (if no evidence submitted):**
```clarity
(contract-call? .dispute-resolution-contract cancel-dispute u1)
```

### 🤝 For Defendants

**Submit Counter-Evidence:**
```clarity
(contract-call? .dispute-resolution-contract submit-evidence 
  u1
  u"Payment was sent via different method on 2024-01-16")
```

**Withdraw (concede dispute):**
```clarity
(contract-call? .dispute-resolution-contract withdraw-as-defendant u1)
```

### ⚖️ For Arbiters (Resolution)

**Vote on Dispute:**
```clarity
(contract-call? .dispute-resolution-contract vote-on-dispute 
  u1
  "plaintiff"
  u"Evidence clearly shows non-payment")
```

**Resolve Dispute:**
```clarity
(contract-call? .dispute-resolution-contract resolve-dispute u1)
```

## 🔍 Query Functions

### Get Dispute Information
```clarity
(contract-call? .dispute-resolution-contract get-dispute u1)
```

### Check Arbiter Profile
```clarity
(contract-call? .dispute-resolution-contract get-arbiter-profile 'ST1ARBITER-ADDRESS)
```

### View Evidence
```clarity
(contract-call? .dispute-resolution-contract get-dispute-evidence u1 u1)
```

### Calculate Costs
```clarity
(contract-call? .dispute-resolution-contract calculate-total-cost u1000000 'ST1ARBITER-ADDRESS)
```

## 💰 Fee Structure

- **Platform Fee**: 2.5% of dispute amount (configurable by contract owner)
- **Arbiter Fee**: Set by individual arbiters (typically 1-10%)
- **Minimum Dispute**: 1 STX (configurable by contract owner)

## 🔐 Security Features

- ✅ **Escrow Protection** - Funds locked until resolution
- ✅ **Role-based Access** - Only authorized parties can perform actions  
- ✅ **State Validation** - Prevents invalid state transitions
- ✅ **Emergency Withdrawal** - Owner can withdraw after 144k blocks (~100 days)
- ✅ **Evidence Integrity** - Immutable evidence submission

## 📊 Reputation System

Arbiters build reputation through:
- **Success Rate** - Percentage of successfully resolved disputes
- **Total Disputes** - Number of cases handled
- **Reputation Score** - Calculated score from 50-100 based on performance

## 🎯 Contract States

| State | Description |
|-------|-------------|
| `open` | 📭 Active dispute, accepting evidence |
| `resolved` | ✅ Completed by arbiter decision |
| `cancelled` | ❌ Cancelled by plaintiff (no evidence) |
| `defendant-withdrew` | 🏳️ Defendant conceded |
| `emergency-withdrawn` | 🚨 Emergency withdrawal by owner |

## 🛠️ Development

### Testing
```bash
clarinet test
```

### Check Contract
```bash
clarinet check
```

### Deploy
```bash
clarinet deploy
```

## 📈 Example Workflow

1. 🧑‍⚖️ **Arbiter Registration** - Professional arbiters register with fee rates
2. 📝 **Dispute Creation** - Plaintiff creates dispute with escrow deposit
3. 🗂️ **Evidence Phase** - Both parties submit supporting evidence
4. ⚖️ **Arbitration** - Arbiter reviews and votes on outcome
5. 💰 **Resolution** - Automatic payout to winner plus arbiter fee
6. 📊 **Reputation Update** - Arbiter stats updated for future disputes

## 🤝 Contributing

Feel free to submit issues and enhancement requests! This contract serves as an excellent foundation for learning arbitration systems and blockchain-based dispute resolution.

## 📄 License

This project is open source and available under the [MIT License](LICENSE).

---

Built with ❤️ on Stacks blockchain using Clarity smart contracts
