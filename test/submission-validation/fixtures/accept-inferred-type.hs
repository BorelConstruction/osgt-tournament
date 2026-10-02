{-# LANGUAGE Safe #-}

module Submission (submission) where

import GameAPI

submission = bot (const (pure C))
