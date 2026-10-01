{-# LANGUAGE Safe #-}

module GameAPI
  ( Action (..)
  , Bot
  , StrategyM
  , bot
  , uniform
  , simulate
  ) where

import Game (Action (..))
import Randomness (uniform)
import Simulation (simulate)
import Strategy (Bot, StrategyM, bot)
