{-# LANGUAGE Safe #-}

module Submission (submission) where

import GameAPI

inertPragmaText :: String
inertPragmaText = "{-# OPTIONS_GHC -F -pgmF bad-hook #-}"

submission :: Bot
submission = bot (const (pure (if null inertPragmaText then D else C)))
