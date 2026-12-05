{-# LANGUAGE OverloadedStrings #-}

-- | Reading the two inputs a researcher prepares for a tournament: the JSON
-- configuration, which fixes the strategies and every setting that affects
-- matches or scores, and the file holding the two secret master seeds.
module TournamentConfig
  ( TournamentConfig (..)
  , StrategyEntry (..)
  , baselineEntrantIds
  , configBaselineCount
  , configEntrantIds
  , readTournamentConfig
  , readTournamentSeeds
  , rationalText
  ) where

import Baselines (Baseline (baselineName), baselineNameText, baselines)
import Control.Exception (IOException, try)
import Data.Aeson (Value, eitherDecodeStrict', withObject, (.:))
import qualified Data.Aeson.Key as Key
import qualified Data.Aeson.KeyMap as KeyMap
import Data.Aeson.Types (Object, Parser, parseEither)
import qualified Data.ByteString as BS
import qualified Data.ByteString.Char8 as BS8
import Data.Char (isAsciiLower, isAsciiUpper, isDigit, isSpace)
import Data.List (intercalate, isPrefixOf, nub, sort, stripPrefix)
import Data.Ratio (denominator, numerator, (%))
import System.Directory (makeAbsolute)
import System.FilePath (takeDirectory, (</>))
import TournamentSeeds
  ( TournamentSeeds (..)
  , parseBotMasterSeedHex
  , parseDepthMasterSeedHex
  )

-- | Settings that determine a tournament's matches and scores. The file must
-- state every one of them; there are no defaults.
data TournamentConfig = TournamentConfig
  { configRepetitionsPerPair :: !Int
  , configStopProbability :: !Rational
  , -- | The most simulate calls one final bot run may make.
    configSimulateCallLimit :: !Int
  , configIncludeSelfPlay :: !Bool
  , -- | Whether the development baselines enter as well, after the
    -- strategies (see 'configEntrantIds').
    configIncludeBaselines :: !Bool
  , -- | Whether every run of a repetition gets the same seeds
    -- ('TournamentSeeds.SharedSeeds'), so that entrants that play in exactly
    -- the same way produce identical results. Otherwise every run gets seeds
    -- of its own ('TournamentSeeds.IndependentSeeds').
    configSharedSeeds :: !Bool
  , -- | Wall-clock limit for one final bot run, including process start-up.
    configRunTimeoutSeconds :: !Int
  , -- | Heap cap of the process that performs one final bot run.
    configRunMemoryLimitMegabytes :: !Int
  , -- | Strategies in configuration order, which fixes the match list.
    configStrategies :: [StrategyEntry]
  }

-- | The IDs of every entrant, in position order: the configured strategies,
-- then the development baselines when the configuration includes them.
configEntrantIds :: TournamentConfig -> [String]
configEntrantIds config =
  map strategyId (configStrategies config)
    ++ (if configIncludeBaselines config then baselineEntrantIds else [])

-- | How many baselines enter: all of them or none.
configBaselineCount :: TournamentConfig -> Int
configBaselineCount config
  | configIncludeBaselines config = length baselines
  | otherwise = 0

-- | The development baselines' tournament IDs, in the order of
-- 'Baselines.baselines', which is also their order in the runner.
baselineEntrantIds :: [String]
baselineEntrantIds =
  [ baselineIdPrefix ++ baselineNameText (baselineName baseline)
  | baseline <- baselines
  ]

-- | Reserved for the baselines, so an ID alone tells whether an entrant is a
-- baseline.
baselineIdPrefix :: String
baselineIdPrefix = "baseline-"

data StrategyEntry = StrategyEntry
  { strategyId :: !String
  , -- | The path as written in the configuration, reported in the summary.
    strategyConfiguredPath :: !FilePath
  , -- | The path resolved against the configuration file's directory.
    strategySourcePath :: !FilePath
  }

data RawConfig = RawConfig
  { rawRepetitionsPerPair :: Int
  , rawStopProbability :: String
  , rawSimulateCallLimit :: Int
  , rawIncludeSelfPlay :: Bool
  , rawIncludeBaselines :: Bool
  , rawSharedSeeds :: Bool
  , rawRunTimeoutSeconds :: Int
  , rawRunMemoryLimitMegabytes :: Int
  , rawStrategies :: [(String, FilePath)]
  }

-- | Read and check a configuration file. Relative strategy paths are resolved
-- against the directory that contains the configuration file.
readTournamentConfig :: FilePath -> IO (Either String TournamentConfig)
readTournamentConfig configPath = do
  readResult <- try (BS.readFile configPath)
  case readResult of
    Left exception ->
      pure
        ( Left
            ( "could not read the tournament configuration: "
                ++ show (exception :: IOException)
            )
        )
    Right bytes ->
      case eitherDecodeStrict' bytes >>= parseEither parseRawConfig of
        Left message ->
          pure (Left ("invalid tournament configuration: " ++ message))
        Right raw ->
          case checkRawConfig raw of
            Left message ->
              pure (Left ("invalid tournament configuration: " ++ message))
            Right stopProbability -> do
              configDirectory <- takeDirectory <$> makeAbsolute configPath
              pure
                ( Right
                    TournamentConfig
                      { configRepetitionsPerPair = rawRepetitionsPerPair raw
                      , configStopProbability = stopProbability
                      , configSimulateCallLimit = rawSimulateCallLimit raw
                      , configIncludeSelfPlay = rawIncludeSelfPlay raw
                      , configIncludeBaselines = rawIncludeBaselines raw
                      , configSharedSeeds = rawSharedSeeds raw
                      , configRunTimeoutSeconds = rawRunTimeoutSeconds raw
                      , configRunMemoryLimitMegabytes = rawRunMemoryLimitMegabytes raw
                      , configStrategies =
                          [ StrategyEntry
                              { strategyId = identifier
                              , strategyConfiguredPath = path
                              , strategySourcePath = configDirectory </> path
                              }
                          | (identifier, path) <- rawStrategies raw
                          ]
                      }
                )

-- | Parse the configuration's JSON shape. Unknown fields are rejected so that
-- a misspelled setting cannot be silently ignored.
parseRawConfig :: Value -> Parser RawConfig
parseRawConfig =
  withObject "tournament configuration" $ \fields -> do
    requireOnlyFields
      [ "repetitions_per_pair"
      , "simulation_depth_stop_probability"
      , "simulate_call_limit"
      , "include_self_play"
      , "include_baselines"
      , "shared_seeds"
      , "run_timeout_seconds"
      , "run_memory_limit_megabytes"
      , "strategies"
      ]
      fields
    strategyValues <- fields .: "strategies"
    RawConfig
      <$> fields .: "repetitions_per_pair"
      <*> fields .: "simulation_depth_stop_probability"
      <*> fields .: "simulate_call_limit"
      <*> fields .: "include_self_play"
      <*> fields .: "include_baselines"
      <*> fields .: "shared_seeds"
      <*> fields .: "run_timeout_seconds"
      <*> fields .: "run_memory_limit_megabytes"
      <*> mapM parseStrategy strategyValues

parseStrategy :: Value -> Parser (String, FilePath)
parseStrategy =
  withObject "strategy" $ \fields -> do
    requireOnlyFields ["id", "path"] fields
    (,) <$> fields .: "id" <*> fields .: "path"

requireOnlyFields :: [Key.Key] -> Object -> Parser ()
requireOnlyFields allowed fields =
  case filter (`notElem` allowed) (KeyMap.keys fields) of
    [] -> pure ()
    unknown ->
      fail
        ( "unknown field(s): "
            ++ intercalate ", " (map (show . Key.toString) unknown)
        )

-- | Check the values that JSON types alone cannot constrain, and return the
-- parsed stop probability.
checkRawConfig :: RawConfig -> Either String Rational
checkRawConfig raw
  | rawRepetitionsPerPair raw < 1 =
      Left "repetitions_per_pair must be at least 1"
  | rawSimulateCallLimit raw < 1 =
      Left "simulate_call_limit must be at least 1"
  | rawRunTimeoutSeconds raw < 1
      || rawRunTimeoutSeconds raw > maxBound `div` 1000000 =
      Left "run_timeout_seconds must be a positive whole number"
  -- GHC's runtime needs room for its allocation area, so very small caps
  -- would fail every run rather than limit it.
  | rawRunMemoryLimitMegabytes raw < minimumRunMemoryLimitMegabytes =
      Left
        ( "run_memory_limit_megabytes must be at least "
            ++ show minimumRunMemoryLimitMegabytes
        )
  | null identifiers =
      Left "strategies must list at least one strategy"
  -- With baselines, even a single strategy has opponents.
  | not (rawIncludeSelfPlay raw)
      && not (rawIncludeBaselines raw)
      && length identifiers < 2 =
      Left "without self-play or baselines, a tournament needs at least two strategies"
  | any (not . validIdentifier) identifiers =
      Left
        "each strategy id must be 1 to 128 characters long and use only letters, digits, '.', '_', or '-'"
  | any (baselineIdPrefix `isPrefixOf`) identifiers =
      Left
        ( "strategy ids may not begin with "
            ++ show baselineIdPrefix
            ++ ", which names the development baselines"
        )
  | length (nub identifiers) /= length identifiers =
      Left "strategy ids must be unique"
  | any (null . snd) (rawStrategies raw) =
      Left "each strategy must have a nonempty path"
  | otherwise = parseProbability (rawStopProbability raw)
  where
    identifiers = map fst (rawStrategies raw)

minimumRunMemoryLimitMegabytes :: Int
minimumRunMemoryLimitMegabytes = 32

validIdentifier :: String -> Bool
validIdentifier identifier =
  not (null identifier)
    && length identifier <= 128
    && all allowed identifier
  where
    allowed character =
      isAsciiLower character
        || isAsciiUpper character
        || isDigit character
        || character `elem` ("._-" :: String)

-- | Read an exact probability written as @"n/d"@ (or a whole @"1"@). Decimal
-- notation is refused so the configured value is never rounded.
parseProbability :: String -> Either String Rational
parseProbability text =
  case break (== '/') text of
    (numeratorText, '/' : denominatorText) -> fromParts numeratorText denominatorText
    (numeratorText, _) -> fromParts numeratorText "1"
  where
    fromParts numeratorText denominatorText =
      case (readDigits numeratorText, readDigits denominatorText) of
        (Just top, Just bottom)
          | top > 0 && top <= bottom -> Right (top % bottom)
        _ ->
          Left
            "simulation_depth_stop_probability must be a fraction \"n/d\" with 0 < n/d <= 1"
    readDigits value
      | not (null value) && all isDigit value = Just (read value :: Integer)
      | otherwise = Nothing

rationalText :: Rational -> String
rationalText value =
  show (numerator value) ++ "/" ++ show (denominator value)

-- | Read the two secret master seeds from a file with exactly two lines,
-- @depth=@ and @bot=@, each followed by 64 hexadecimal digits, in either
-- order. This is the format that the README's generation command prints.
-- Error messages never quote the file's contents.
readTournamentSeeds :: FilePath -> IO (Either String TournamentSeeds)
readTournamentSeeds seedsPath = do
  readResult <- try (BS.readFile seedsPath)
  pure $
    case readResult of
      Left exception ->
        Left ("could not read the seeds file: " ++ show (exception :: IOException))
      Right bytes -> parseSeedsText (BS8.unpack bytes)

parseSeedsText :: String -> Either String TournamentSeeds
parseSeedsText text =
  case sort (filter (not . null) (map trimEnd (lines text))) of
    [botLine, depthLine]
      | Just botHex <- stripPrefix "bot=" botLine
      , Just depthHex <- stripPrefix "depth=" depthLine ->
          TournamentSeeds
            <$> parseDepthMasterSeedHex depthHex
            <*> parseBotMasterSeedHex botHex
    _ ->
      Left
        "the seeds file must contain exactly two lines: depth= and bot=, each followed by 64 hexadecimal digits"
  where
    trimEnd = reverse . dropWhile isSpace . reverse
