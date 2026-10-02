{-# LANGUAGE Safe, BlockArguments #-}

module Submission (submission) where

import GameAPI

submission :: Bot
submission = bot \_ -> pure C
