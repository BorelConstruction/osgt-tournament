{-# LANGUAGE
  Safe,
  CPP
  #-}

module Submission (submission) where

import GameAPI

submission :: Bot
submission = bot (const (pure C))
