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
  , MatchKey (..)
  , TournamentSeeding (..)
  , deriveTournamentStopSeed
  , deriveTournamentBotSeed
  , randomnessFormatVersion
  ) where

import Crypto.Hash.Algorithms (SHA256)
import Crypto.MAC.HMAC (HMAC, hmac)
import qualified Data.ByteArray as ByteArray
import Data.Bits ((.&.), (.|.), shiftL, shiftR)
import qualified Data.ByteString as ByteString
import Data.ByteString (ByteString)
import qualified Data.ByteString.Builder as Builder
import qualified Data.ByteString.Char8 as Char8
import qualified Data.ByteString.Lazy as LazyByteString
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

-- | A public number that identifies one match. The development suite and the
-- match command derive each match's seeds from it ('deriveStopSeed'), so they
-- must give every new match a different number; using the same number and the
-- same master seeds again produces the same random choices. The tournament
-- also numbers its matches, but only to name them in its logs: it derives
-- their seeds from a 'MatchKey' instead.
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

-- | Identifies one tournament match by what it is, not by its place in the
-- match list: the IDs of its two entrants, as the configuration names them,
-- and its repetition. Player A's entrant comes first, but the derivation sorts
-- the two IDs ('deriveTournamentStopSeed'), so a match keeps its random values
-- when the configuration lists its entrants in another order or gains
-- entrants.
data MatchKey = MatchKey
  { matchKeyEntrantA :: !String
  , matchKeyEntrantB :: !String
  , matchKeyRepetition :: !Int
  }
  deriving (Eq, Show)

-- | How the final bot runs of a tournament get their seeds.
data TournamentSeeding
  = -- | Each run gets seeds of its own, derived from its match's key and from
    -- which of the two entrants acts. Different matches, and the two runs of
    -- one match, draw independent values.
    IndependentSeeds
  | -- | Every run of one repetition gets the same seeds, whatever its pair or
    -- position. Entrants that play in exactly the same way then produce
    -- identical results. The two runs of a match draw the same values,
    -- however, so the scores are not those of a tournament with independent
    -- seeds.
    SharedSeeds
  deriving (Eq, Show)

-- | Calculate the secret seed of the stop decisions of the final bot run in
-- the given position of a tournament match.
--
-- With independent seeds, the HMAC message is the label, then the two entrant
-- IDs in sorted order, each as its UTF-8 length in eight big-endian bytes
-- followed by its UTF-8 bytes, then the repetition as eight big-endian bytes,
-- and last one byte: 0 when the run's acting entrant has the first of the
-- sorted IDs and 1 otherwise. In a match against its own copy, player A counts
-- as the first. With shared seeds, the message is the label followed by the
-- repetition alone, so the entrants and the position do not matter.
deriveTournamentStopSeed
  :: TournamentSeeding -> DepthMasterSeed -> MatchKey -> BotPosition -> StopSeed
deriveTournamentStopSeed seeding (DepthMasterSeed master) key position =
  StopSeed
    (hmacSha256 master (tournamentMessage seeding (tournamentStopLabel seeding) key position))

-- | Calculate the secret seed of the random values given to the bot in the
-- given position of a tournament match. The message is built as for
-- 'deriveTournamentStopSeed', under the bot labels.
deriveTournamentBotSeed
  :: TournamentSeeding -> BotMasterSeed -> MatchKey -> BotPosition -> BotSeed
deriveTournamentBotSeed seeding (BotMasterSeed master) key position =
  BotSeed
    (hmacSha256 master (tournamentMessage seeding (tournamentBotLabel seeding) key position))

tournamentMessage :: TournamentSeeding -> ByteString -> MatchKey -> BotPosition -> ByteString
tournamentMessage seeding label key position =
  LazyByteString.toStrict . Builder.toLazyByteString $
    case seeding of
      SharedSeeds -> Builder.byteString label <> repetition
      IndependentSeeds ->
        Builder.byteString label
          <> entrantField first
          <> entrantField second
          <> repetition
          <> Builder.word8 (if actingIsFirst then 0 else 1)
  where
    entrantA = matchKeyEntrantA key
    entrantB = matchKeyEntrantB key
    (first, second)
      | entrantA <= entrantB = (entrantA, entrantB)
      | otherwise = (entrantB, entrantA)
    -- When the IDs are equal, A is the first and B the second.
    actingIsFirst =
      case position of
        BotA -> entrantA <= entrantB
        BotB -> entrantB < entrantA
    repetition = Builder.word64BE (fromIntegral (matchKeyRepetition key))
    entrantField identifier =
      let bytes = LazyByteString.toStrict (Builder.toLazyByteString (Builder.stringUtf8 identifier))
       in Builder.word64BE (fromIntegral (ByteString.length bytes)) <> Builder.byteString bytes

-- | The tournament's labels differ from the numbered matches' labels, and the
-- shared labels from the independent ones, so no two rules ever derive the
-- same seed from one pair of master seeds.
tournamentStopLabel :: TournamentSeeding -> ByteString
tournamentStopLabel IndependentSeeds = Char8.pack "osgt/tournament-stop/v1"
tournamentStopLabel SharedSeeds = Char8.pack "osgt/shared-stop/v1"

tournamentBotLabel :: TournamentSeeding -> ByteString
tournamentBotLabel IndependentSeeds = Char8.pack "osgt/tournament-bot/v1"
tournamentBotLabel SharedSeeds = Char8.pack "osgt/shared-bot/v1"

derive :: ByteString -> ByteString -> MatchId -> ByteString
derive master label (MatchId identifier) =
  hmacSha256 master (label <> encodeWord64BigEndian identifier)

hmacSha256 :: ByteString -> ByteString -> ByteString
hmacSha256 key message = ByteArray.convert (hmac key message :: HMAC SHA256)

-- | Names the randomness rules in force: the derivation labels and byte rules
-- in this module, for numbered matches and for tournament matches with
-- independent or shared seeds, the stop and bot generators, the rule that
-- every simulate call takes its run's next stop decision, and the rule that
-- simulations share their caller's random values. Results are comparable only
-- between runs that use the same rules. While the design is still changing, a
-- rule change keeps this value and the git commit identifies the rules (the
-- tournament summary records it); once the design is settled, any rule change
-- must also change this value (design specification, Sections 17.2 and 17.5).
-- Version 2 replaced version 1's single geometric depth per match with a stop
-- decision at every simulate call.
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
