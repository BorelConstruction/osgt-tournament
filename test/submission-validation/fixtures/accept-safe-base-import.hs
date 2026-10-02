{-# LANGUAGE Safe #-}

module Submission (submission) where

import Data.List (null)
import GameAPI

submission :: Bot
submission =
  bot (const (pure (if null ([] :: [()]) then C else D)))
