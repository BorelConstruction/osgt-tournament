module Submission where

import GameAPI

helper :: Bot
helper = bot (const (pure C))
