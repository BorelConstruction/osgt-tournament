module TournamentSeeds
  ( DepthMasterSeed
  , BotMasterSeed
  , TournamentSeeds (..)
  , MatchId (..)
  , BotPosition (..)
  , BotSeed
  , parseDepthMasterSeedHex
  , parseBotMasterSeedHex
  , renderDepthMasterSeedHex
  , renderBotMasterSeedHex
  , StopSeed
  , deriveStopSeed
  , parseStopSeedHex
  , renderStopSeedHex
  , stopSeedBytes
  , deriveBotSeed
  , parseBotSeedHex
  , renderBotSeedHex
  , botSeedBytes
  , randomnessFormatVersion
  ) where

import Crypto.Hash.Algorithms (SHA256)
import Crypto.MAC.HMAC (HMAC, hmac)
import qualified Data.ByteArray as ByteArray
import Data.Bits ((.&.), (.|.), shiftL, shiftR)
import qualified Data.ByteString as ByteString
import Data.ByteString (ByteString)
import qualified Data.ByteString.Char8 as Char8
import Data.Word (Word64, Word8)

-- This module hides these constructors. Callers must use the parsing
-- functions, which accept exactly 256 bits for each master seed.
newtype DepthMasterSeed = DepthMasterSeed ByteString
  deriving (Eq)

newtype BotMasterSeed = BotMasterSeed ByteString
  deriving (Eq)

-- | The tournament has two secret seeds. The depth master seed controls how
-- deep simulations go: it seeds the stop decisions of every final bot run. The
-- bot master seed controls the random values given to bots. This type has no
-- 'Show' instance. Code must call a named rendering function to convert either
-- secret to text.
data TournamentSeeds = TournamentSeeds
  { tournamentDepthMasterSeed :: !DepthMasterSeed
  , tournamentBotMasterSeed :: !BotMasterSeed
  }
  deriving (Eq)

-- | A public number that identifies one match. Tournament setup code must give
-- every new match a different number. Using the same number and the same
-- tournament seeds again produces the same random choices.
newtype MatchId = MatchId Word64
  deriving (Eq, Ord, Show)

data BotPosition = BotA | BotB
  deriving (Eq, Show)

newtype StopSeed = StopSeed ByteString

newtype BotSeed = BotSeed ByteString

parseDepthMasterSeedHex :: String -> Either String DepthMasterSeed
parseDepthMasterSeedHex encoded =
  fmap DepthMasterSeed (parseMasterSeedHex "depth master seed" encoded)

parseBotMasterSeedHex :: String -> Either String BotMasterSeed
parseBotMasterSeedHex encoded =
  fmap BotMasterSeed (parseMasterSeedHex "bot master seed" encoded)

renderDepthMasterSeedHex :: DepthMasterSeed -> String
renderDepthMasterSeedHex (DepthMasterSeed bytes) = renderHex bytes

renderBotMasterSeedHex :: BotMasterSeed -> String
renderBotMasterSeedHex (BotMasterSeed bytes) = renderHex bytes

-- | Calculate the secret seed of the stop decisions of the final bot run in
-- the given position. The two positions use different labels, so the two runs
-- of a match stop independently.
deriveStopSeed :: DepthMasterSeed -> MatchId -> BotPosition -> StopSeed
deriveStopSeed (DepthMasterSeed master) matchId position =
  StopSeed (derive master (stopDerivationLabel position) matchId)

-- | Read one derived stop seed. As with bot seeds, the tournament parent sends
-- each child process only the seeds of its own run.
parseStopSeedHex :: String -> Either String StopSeed
parseStopSeedHex encoded =
  fmap StopSeed (parseMasterSeedHex "stop seed" encoded)

-- | Write one derived stop seed as 64 lowercase hexadecimal characters. Like a
-- bot seed, the result is secret while its match's master seeds are; never
-- write it to a log.
renderStopSeedHex :: StopSeed -> String
renderStopSeedHex (StopSeed bytes) = renderHex bytes

stopSeedBytes :: StopSeed -> ByteString
stopSeedBytes (StopSeed bytes) = bytes

deriveBotSeed :: BotMasterSeed -> MatchId -> BotPosition -> BotSeed
deriveBotSeed (BotMasterSeed master) matchId position =
  BotSeed (derive master (botDerivationLabel position) matchId)

-- | Read one derived bot seed. The tournament parent derives each seed from the
-- secret bot master seed and sends it to the child process that runs that bot,
-- so the child never holds a master seed. Tests also use this function to
-- compare cryptographic output with expected values.
parseBotSeedHex :: String -> Either String BotSeed
parseBotSeedHex encoded =
  fmap BotSeed (parseMasterSeedHex "bot seed" encoded)

-- | Write one derived bot seed as 64 lowercase hexadecimal characters, so the
-- tournament parent can send it to a child process. The result is secret
-- while its match's master seeds are; never write it to a log.
renderBotSeedHex :: BotSeed -> String
renderBotSeedHex (BotSeed bytes) = renderHex bytes

botSeedBytes :: BotSeed -> ByteString
botSeedBytes (BotSeed bytes) = bytes

derive :: ByteString -> ByteString -> MatchId -> ByteString
derive master label (MatchId identifier) =
  ByteArray.convert
    (hmac master (label <> encodeWord64BigEndian identifier) :: HMAC SHA256)

-- | Names the randomness rules in force: the derivation labels and byte rules
-- below, the stop and bot generators, the rule that every simulate call takes
-- its run's next stop decision, and the rule that simulations share their
-- caller's random values. Results are comparable only between runs that use
-- the same rules. While the design is still changing, a rule change keeps this
-- value and the git commit identifies the rules; once the design is settled,
-- any rule change must also change this value (design specification, Sections
-- 17.2 and 17.5). Version 2 replaced version 1's single geometric depth per
-- match with a stop decision at every simulate call.
randomnessFormatVersion :: String
randomnessFormatVersion = "v2"

stopDerivationLabel :: BotPosition -> ByteString
stopDerivationLabel BotA = Char8.pack "osgt/stop-a/v1"
stopDerivationLabel BotB = Char8.pack "osgt/stop-b/v1"

botDerivationLabel :: BotPosition -> ByteString
botDerivationLabel BotA = Char8.pack "osgt/bot-a/v1"
botDerivationLabel BotB = Char8.pack "osgt/bot-b/v1"

encodeWord64BigEndian :: Word64 -> ByteString
encodeWord64BigEndian value =
  ByteString.pack
    [ fromIntegral (value `shiftR` 56)
    , fromIntegral (value `shiftR` 48)
    , fromIntegral (value `shiftR` 40)
    , fromIntegral (value `shiftR` 32)
    , fromIntegral (value `shiftR` 24)
    , fromIntegral (value `shiftR` 16)
    , fromIntegral (value `shiftR` 8)
    , fromIntegral value
    ]

parseMasterSeedHex :: String -> String -> Either String ByteString
parseMasterSeedHex label encoded
  | length encoded /= encodedSeedLength =
      Left (label ++ " must contain exactly 64 hexadecimal characters")
  | otherwise = ByteString.pack <$> parsePairs encoded
  where
    parsePairs [] = Right []
    parsePairs (high : low : rest) = do
      highValue <- parseHexDigit label high
      lowValue <- parseHexDigit label low
      let byte = highValue `shiftL` 4 .|. lowValue
      fmap (byte :) (parsePairs rest)
    parsePairs _ =
      Left (label ++ " must contain exactly 64 hexadecimal characters")

parseHexDigit :: String -> Char -> Either String Word8
parseHexDigit label character
  | character >= '0' && character <= '9' =
      Right (fromIntegral (fromEnum character - fromEnum '0'))
  | character >= 'a' && character <= 'f' =
      Right (fromIntegral (fromEnum character - fromEnum 'a' + 10))
  | character >= 'A' && character <= 'F' =
      Right (fromIntegral (fromEnum character - fromEnum 'A' + 10))
  | otherwise = Left (label ++ " contains a non-hexadecimal character")

renderHex :: ByteString -> String
renderHex = concatMap renderByte . ByteString.unpack
  where
    renderByte byte =
      [ hexDigits !! fromIntegral (byte `shiftR` 4)
      , hexDigits !! fromIntegral (byte .&. 0x0f)
      ]

hexDigits :: String
hexDigits = "0123456789abcdef"

encodedSeedLength :: Int
encodedSeedLength = 64
