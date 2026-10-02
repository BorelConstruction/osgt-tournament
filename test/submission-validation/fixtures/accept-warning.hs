{-# LANGUAGE Safe #-}

module Submission (submission) where

import Data.Maybe (isJust)
import GameAPI

submission :: Bot
submission = bot (const (pure C))
