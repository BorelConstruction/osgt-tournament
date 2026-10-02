{-# OPTIONS_GHC -O2 #-}

module Submission (submission) where

import GameAPI

submission :: Bot
submission = bot (const (pure C))
