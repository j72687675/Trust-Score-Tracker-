# 🎯 Trust Score Tracker

A decentralized reputation system built on Stacks blockchain that enables users to build and track trust scores through peer-to-peer interactions and reviews.

## 🌟 Features

- 👤 **User Registration**: Simple onboarding with initial trust score
- 🔒 **Staking System**: Stake STX tokens to become verified and gain more influence  
- ⭐ **Review System**: Submit reviews and ratings for other users
- 🛡️ **Dispute Resolution**: Challenge unfair reviews through moderator system
- 📊 **Reputation Tiers**: Automatic tier classification based on trust scores
- 💰 **Stake Management**: Withdraw stakes when maintaining high trust scores

## 🚀 Getting Started

### Prerequisites
- Clarinet CLI installed
- Stacks wallet with STX tokens

### Installation

```bash
git clone <your-repo>
cd trust-score-tracker
clarinet console
```

## 📖 Usage Guide

### 1️⃣ Register as User
```clarity
(contract-call? .trust-score-tracker register-user)
```

### 2️⃣ Stake Tokens (Optional - for verification)
```clarity
(contract-call? .trust-score-tracker stake-tokens)
```

### 3️⃣ Submit Review
```clarity
(contract-call? .trust-score-tracker submit-review 'ST1PQHQKV0RJXZFY1DGX8MNSNYVE3VGZJSRTPGZGM u750 "transaction")
```

### 4️⃣ Check Trust Score
```clarity
(contract-call? .trust-score-tracker get-trust-score 'ST1PQHQKV0RJXZFY1DGX8MNSNYVE3VGZJSRTPGZGM)
```

### 5️⃣ View User Profile
```clarity
(contract-call? .trust-score-tracker get-user-profile 'ST1PQHQKV0RJXZFY1DGX8MNSNYVE3VGZJSRTPGZGM)
```

## 🏆 Reputation Tiers

| Score Range | Tier | Description |
|-------------|------|-------------|
| 900-1000 | 🌟 EXCELLENT | Highest trust level |
| 750-899 | ✨ VERY_GOOD | Very reliable user |
| 600-749 | 👍 GOOD | Trustworthy user |
| 400-599 | 😐 FAIR | Average reputation |
| 200-399 | 👎 POOR | Below average |
| 0-199 | ❌ VERY_POOR | Low trust level |

## 🔧 Core Functions

### Public Functions
- `register-user()` - Register new user account
- `stake-tokens()` - Stake STX for verification status
- `submit-review(reviewee, score, type)` - Submit user review
- `dispute-review(reviewer, reviewee)` - Challenge unfair review
- `withdraw-stake()` - Withdraw staked tokens (requires score ≥ 700)

### Read-Only Functions  
- `get-user-profile(user)` - Get complete user data
- `get-trust-score(user)` - Get user's current trust score
- `get-user-stats(user)` - Get user statistics summary
- `calculate-reputation-tier(user)` - Get reputation tier
- `get-contract-stats()` - Get overall contract statistics

## ⚙️ Configuration

- **Initial Score**: 500 points for new users
- **Score Range**: 0-1000 points
- **Stake Amount**: 1 STX for verification
- **Verified User Bonus**: 2x review impact weight
- **Minimum Withdrawal Score**: 700 points

## 🛠️ Development

### Testing
```bash
clarinet test
```

### Deploy
```bash
clarinet deploy --testnet
```

## 🤝 Contributing

1. Fork the repository
2. Create feature branch (`git checkout -b feature/amazing-feature`)
3. Commit changes (`git commit -m 'Add amazing feature'`)
4. Push to branch (`git push origin feature/amazing-feature`)
5. Open Pull Request

## 📄 License

This project is licensed under the MIT License.

## 🔗 Links

- [Stacks Documentation](https://docs.stacks.co/)
- [Clarity Language Reference](https://docs.stacks.co/clarity/)
- [Clarinet Documentation](https://github.com/hirosystems/clarinet)
```

**Git Commit Message:**
```
feat: implement trust score tracker MVP with staking and review system
```

**GitHub Pull Request Title:**
```
🎯 Add Trust Score Tracker MVP - Dec 

