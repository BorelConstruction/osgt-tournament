module Submission (submission) where

import GameAPI

-- A literal pragma opener in a comment is forbidden too.
-- {-# LANGUAGE Safe #-}

submission :: Bot
submission = bot (const (pure C))
