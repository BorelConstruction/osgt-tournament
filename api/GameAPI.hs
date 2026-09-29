{-# LANGUAGE Safe #-}

module GameAPI
  ( Action (..)
  , Bot
  , StrategyM
  , bot
  , coin
  , simulate
  ) where

import Game (Action (..))
import Randomness (coin)
import Simulation (simulate)
import Strategy (Bot, StrategyM, bot)
