{-# LANGUAGE Trustworthy #-}

module Submission (submission) where

import GameAPI

submission :: Bot
submission = bot (const (pure C))
