{-# LANGUAGE Safe #-}

module Strategy
  ( Bot (..)
  , StrategyM (..)
  , Env (..)
  , bot
  ) where

import Game (Action)

-- | A submitted bot is an ordinary function from an opaque opponent to a
-- strategy computation. The constructor is exposed only from the private
-- runner library; 'GameAPI' exports 'Bot' abstractly.
data Bot = HiddenBot (Bot -> StrategyM Action)

-- | A strategy computation runs against the context supplied by the trusted
-- runtime. Its constructor is not available through the submission API.
newtype StrategyM a = HiddenM (Env -> IO a)

-- | Private execution context. Simulation depth is immutable for an execution
-- frame, while the runner-provided coin handler owns the threaded generator.
data Env = Env
  { remainingSimulationDepth :: !Integer
  , runCoinOperation :: Rational -> IO Bool
  }

instance Functor StrategyM where
  fmap transform (HiddenM action) =
    HiddenM $ \environment ->
      fmap transform (action environment)

instance Applicative StrategyM where
  pure value = HiddenM $ \_ -> pure value
  HiddenM makeFunction <*> HiddenM makeArgument =
    HiddenM $ \environment -> do
      function <- makeFunction environment
      argument <- makeArgument environment
      pure (function argument)

instance Monad StrategyM where
  HiddenM action >>= continue =
    HiddenM $ \environment -> do
      value <- action environment
      case continue value of
        HiddenM nextAction -> nextAction environment

-- | Construct a bot without exposing its representation to submissions.
bot :: (Bot -> StrategyM Action) -> Bot
bot = HiddenBot
