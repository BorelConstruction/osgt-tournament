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
  ) where

import Game (Action (C, D))
import Randomness (uniform)
import Simulation (simulate)
import Strategy (Bot, StrategyM, bot)

data BaselineName
  = Cooperate
  | Defect
  | Fair
  | CoinToss
  | EpsilonNaiveFair
  | Exploit
  | Punish
  deriving (Eq, Ord, Show, Enum, Bounded)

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

baselines :: [Baseline]
baselines =
  [ Baseline Cooperate cooperateBot
  , Baseline Defect defectBot
  , Baseline Fair fairBot
  , Baseline CoinToss coinTossBot
  , Baseline EpsilonNaiveFair epsilonNaiveFairBot
  , Baseline Exploit exploitBot
  , Baseline Punish punishBot
  ]

cooperateBot :: Bot
cooperateBot = bot (const (pure C))

defectBot :: Bot
defectBot = bot (const (pure D))

fairBot :: Bot
fairBot = bot (mirrorAs fairBot)

coinTossBot :: Bot
coinTossBot = bot $ \_ -> do
  outcome <- uniform 2
  pure (if outcome == 0 then C else D)

epsilonNaiveFairBot :: Bot
epsilonNaiveFairBot = bot $ \opponent -> do
  draw <- uniform epsilonNaiveFairDenominator
  if draw == 0
    then pure C
    else mirrorAs epsilonNaiveFairBot opponent

epsilonNaiveFairDenominator :: Integer
epsilonNaiveFairDenominator = 10

exploitBot :: Bot
exploitBot = bot $ \opponent -> do
  responseToDefector <- simulate opponent defectBot
  case responseToDefector of
    Just C -> pure D
    _ -> mirrorAs exploitBot opponent

punishBot :: Bot
punishBot = bot $ \opponent -> do
  responseToCooperator <- simulate opponent cooperateBot
  case responseToCooperator of
    Just D -> pure D
    _ -> mirrorAs punishBot opponent

mirrorAs :: Bot -> Bot -> StrategyM Action
mirrorAs self opponent = do
  simulatedAction <- simulate opponent self
  case simulatedAction of
    Nothing -> pure C
    Just action -> pure action
