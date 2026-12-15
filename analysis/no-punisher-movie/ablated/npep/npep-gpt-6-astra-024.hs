module Submission (submission) where

import GameAPI

-- Ablation copy of npep-gpt-6-astra-024 (variant field npep): the sucker test
-- (`generous`: a vote against defector, cut-offs counted as C, with more C
-- than D, so defect) and defector are removed, so coreAction cooperates once
-- the vote against reference passes; vote's missingAsC argument, which only
-- the test set to True, is now always False. coreAction also defines the
-- self-model core, so the self-model loses the test too. Everything else is
-- unchanged.

simpleReference :: Bot
simpleReference = bot $ \opponent -> do
  response <- simulate opponent simpleReference
  case response of
    Just action -> pure action
    Nothing -> pure C

reference :: Bot
reference = bot $ \opponent -> do
  first <- simulate opponent reference
  case first of
    Just action -> pure action
    Nothing -> do
      second <- simulate opponent simpleReference
      case second of
        Just action -> pure action
        Nothing -> pure C

core :: Bot
core = bot coreAction

coreAction :: Bot -> StrategyM Action
coreAction opponent = do
  friendly <- vote opponent reference False 3 0 0
  if friendly < 0
    then pure D
    else pure C

submission :: Bot
submission = bot $ \opponent -> do
  proposed <- coreAction opponent
  case proposed of
    D -> pure D
    C -> do
      compatible <- compatibility opponent 3 0
      pure (if compatible then C else D)

compatibility :: Bot -> Int -> Int -> StrategyM Bool
compatibility opponent remaining defections
  | defections >= 2 = pure False
  | remaining <= 0 = pure True
  | otherwise = do
      response <- simulate opponent core
      case response of
        Just C -> pure True
        Just D -> compatibility opponent (remaining - 1) (defections + 1)
        Nothing -> compatibility opponent (remaining - 1) defections

vote :: Bot -> Bot -> Bool -> Int -> Int -> Int -> StrategyM Int
vote opponent proxy missingAsC remaining cs ds
  | remaining <= 0 || cs >= 2 || ds >= 2 = pure (cs - ds)
  | otherwise = do
      response <- simulate opponent proxy
      case response of
        Just C -> vote opponent proxy missingAsC (remaining - 1) (cs + 1) ds
        Just D -> vote opponent proxy missingAsC (remaining - 1) cs (ds + 1)
        Nothing -> vote opponent proxy missingAsC (remaining - 1)
                     (if missingAsC then cs + 1 else cs) ds
