module Strategy
  ( Bot (..)
  , Plan (..)
  , bot
  , finish
  , coin
  , simulate
  ) where

import Game (Action)

-- | A bot builds a plan after receiving an opaque opponent.
data Bot = Bot (Bot -> Plan)

-- | Requests made by a bot. Callbacks construct the rest of the plan once the
-- trusted interpreter supplies an operation's result.
data Plan
  = Return Action
  | Coin Rational (Bool -> Plan)
  | Simulate Bot Bot (Maybe Action -> Plan)

bot :: (Bot -> Plan) -> Bot
bot = Bot

finish :: Action -> Plan
finish = Return

coin :: Rational -> (Bool -> Plan) -> Plan
coin = Coin

simulate :: Bot -> Bot -> (Maybe Action -> Plan) -> Plan
simulate = Simulate
