{-# OPTIONS_GHC -fplugin=Missing.Validation.Plugin #-}

module Submission (submission) where

import GameAPI

submission :: Bot
submission = bot (const (pure C))
