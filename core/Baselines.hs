module Baselines
  ( BaselineName (..)
  , Baseline (..)
  , baselineNameText
  , baselines
  , cooperateBot
  , defectBot
  , fairBot
  , coinTossBot
  , epsilonNaiveFairBot
  , epsilonNaiveFairDenominator
  , exploitBot
  , punishBot
  , budgetBurnerBot
  ) where

import Game (Action (C, D))
import Randomness (uniform)
import Simulation (simulate)
import Strategy (Bot, StrategyM, bot)

-- | Stable identifiers for the public development baselines.
data BaselineName
  = Cooperate
  | Defect
  | Fair
  | CoinToss
  | EpsilonNaiveFair
  | Exploit
  | Punish
  | BudgetBurner
  deriving (Eq, Ord, Show, Enum, Bounded)

-- | A named repository-provided bot available to the baseline runner.
data Baseline = Baseline
  { baselineName :: !BaselineName
  , baselineBot :: Bot
  }

baselineNameText :: BaselineName -> String
baselineNameText Cooperate = "cooperate"
baselineNameText Defect = "defect"
baselineNameText Fair = "fair"
baselineNameText CoinToss = "coin_toss"
baselineNameText EpsilonNaiveFair = "epsilon_naive_fair"
baselineNameText Exploit = "exploit"
baselineNameText Punish = "punish"
baselineNameText BudgetBurner = "budget_burner"

-- | The order is part of the development suite's stable match schedule.
-- Append new baselines rather than reordering existing entries.
baselines :: [Baseline]
baselines =
  [ Baseline Cooperate cooperateBot
  , Baseline Defect defectBot
  , Baseline Fair fairBot
  , Baseline CoinToss coinTossBot
  , Baseline EpsilonNaiveFair epsilonNaiveFairBot
  , Baseline Exploit exploitBot
  , Baseline Punish punishBot
  , Baseline BudgetBurner budgetBurnerBot
  ]

cooperateBot :: Bot
cooperateBot = bot (const (pure C))

defectBot :: Bot
defectBot = bot (const (pure D))

-- | Copy the opponent's action when simulation is available. Cooperate at
-- the depth cutoff so mutual FairBot simulation resolves to cooperation.
-- This is the specification's FaitBot.
fairBot :: Bot
fairBot = bot (mirrorAs fairBot)

-- | This is the specification's RandomBot.
coinTossBot :: Bot
coinTossBot = bot $ \_ -> do
  outcome <- uniform 2
  pure (if outcome == 0 then C else D)

-- | Cooperate without simulating when @uniform 10@ returns zero, which
-- happens with probability epsilon = 1/10. Otherwise mirror the opponent as
-- 'fairBot' does, but simulate the opponent against this bot rather than
-- against 'fairBot'.
--
-- This follows the epsilon-grounded FairBot of Oesterheld (2019). Here the
-- sampled depth limit already ends every simulation chain, so epsilon does not
-- have to guarantee termination. Its remaining effect is unconditional
-- cooperation with probability epsilon, including against 'defectBot'.
-- Mutual play with a copy of itself always cooperates: each level either
-- cooperates directly or copies a level that does, and the cutoff cooperates.
epsilonNaiveFairBot :: Bot
epsilonNaiveFairBot = bot $ \opponent -> do
  draw <- uniform epsilonNaiveFairDenominator
  if draw == 0
    then pure C
    else mirrorAs epsilonNaiveFairBot opponent

-- | 'epsilonNaiveFairBot' cooperates unconditionally with probability
-- @1 / epsilonNaiveFairDenominator@.
epsilonNaiveFairDenominator :: Integer
epsilonNaiveFairDenominator = 10

-- | Test whether the opponent is exploitable by simulating it against
-- 'defectBot'. If the opponent would still cooperate, defect. Otherwise
-- mirror the opponent, simulating it against this bot.
--
-- At the depth cutoff both simulations return 'Nothing', so the bot
-- cooperates.
exploitBot :: Bot
exploitBot = bot $ \opponent -> do
  responseToDefector <- simulate opponent defectBot
  case responseToDefector of
    Just C -> pure D
    _ -> mirrorAs exploitBot opponent

-- | Test whether the opponent exploits unconditional cooperators by
-- simulating it against 'cooperateBot'. If the opponent would defect there,
-- defect. Otherwise mirror the opponent, simulating it against this bot.
--
-- At the depth cutoff both simulations return 'Nothing', so the bot
-- cooperates.
punishBot :: Bot
punishBot = bot $ \opponent -> do
  responseToCooperator <- simulate opponent cooperateBot
  case responseToCooperator of
    Just D -> pure D
    _ -> mirrorAs punishBot opponent

-- | Spend the whole simulation budget, then defect.
--
-- The budget is the match's sampled depth limit. Repeated simulations at one
-- level do not use it up, because each caller keeps its own depth. Only nested
-- simulations do. A simulation of the opponent would nest only as deeply as
-- the opponent chooses, so this bot simulates itself instead. Each copy
-- simulates another copy one level deeper until the cutoff returns 'Nothing'.
-- The chain therefore reaches the limit in one call per level, never runs the
-- opponent's code, and ignores every result.
budgetBurnerBot :: Bot
budgetBurnerBot = bot $ \opponent -> do
  _ <- simulate budgetBurnerBot opponent
  pure D

-- | Simulate the opponent against the given bot, normally the caller itself,
-- and copy its action. Cooperate when the depth cutoff returns 'Nothing'.
mirrorAs :: Bot -> Bot -> StrategyM Action
mirrorAs self opponent = do
  simulatedAction <- simulate opponent self
  case simulatedAction of
    Nothing -> pure C
    Just action -> pure action
