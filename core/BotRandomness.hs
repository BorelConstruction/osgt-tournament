-- | The two secret random streams of one final bot run: the values that
-- 'Randomness.uniform' returns, and the stop decisions of its simulate calls.
-- Both are ChaCha20 keystreams read as big-endian 64-bit words, keyed by seeds
-- derived from different master seeds.
module BotRandomness
  ( BotGenerator
  , seedBotGenerator
  , sampleBotUniform
  , StopGenerator
  , seedStopGenerator
  , drawStop
  ) where

import qualified Crypto.Cipher.ChaCha as ChaCha
import Data.Bits ((.|.), shiftL)
import qualified Data.ByteString as ByteString
import Data.ByteString (ByteString)
import Data.Word (Word64)
import TournamentSeeds (BotSeed, StopSeed, botSeedBytes, stopSeedBytes)
import UniformSampling (sampleBernoulliWith, sampleUniformWith)

-- | Keeps track of the random values used by one bot run. Submitted code
-- cannot inspect this value. It has no 'Eq' or 'Show' instance, which helps
-- prevent repository code from comparing it or writing it to a log by mistake.
newtype BotGenerator = BotGenerator ChaCha.State

seedBotGenerator :: BotSeed -> BotGenerator
seedBotGenerator seed =
  BotGenerator (initializeChaCha (botSeedBytes seed))

sampleBotUniform
  :: Integer
  -> BotGenerator
  -> (Integer, BotGenerator)
sampleBotUniform = sampleUniformWith nextBotWord

nextBotWord :: BotGenerator -> (Word64, BotGenerator)
nextBotWord (BotGenerator state) =
  case nextChaChaWord state of
    (word, nextState) -> (word, BotGenerator nextState)

-- | Keeps track of the stop decisions of one final bot run. A bot observes a
-- decision only as the 'Nothing' that a stopped simulation returns. Because
-- the stream is a cryptographic keystream, a bot cannot predict later
-- decisions from earlier ones, so it cannot time its simulate calls to avoid
-- stops. Like 'BotGenerator', it has no 'Eq' or 'Show' instance.
newtype StopGenerator = StopGenerator ChaCha.State

seedStopGenerator :: StopSeed -> StopGenerator
seedStopGenerator seed =
  StopGenerator (initializeChaCha (stopSeedBytes seed))

-- | Decide whether one simulate call stops: 'True' with the given exact
-- probability.
drawStop :: Rational -> StopGenerator -> (Bool, StopGenerator)
drawStop = sampleBernoulliWith nextStopWord

nextStopWord :: StopGenerator -> (Word64, StopGenerator)
nextStopWord (StopGenerator state) =
  case nextChaChaWord state of
    (word, nextState) -> (word, StopGenerator nextState)

initializeChaCha :: ByteString -> ChaCha.State
initializeChaCha key = ChaCha.initialize chaChaRounds key chaChaNonce

nextChaChaWord :: ChaCha.State -> (Word64, ChaCha.State)
nextChaChaWord state =
  let (bytes, nextState) =
        ChaCha.generate state 8 :: (ByteString, ChaCha.State)
      word = decodeWord64BigEndian bytes
   in word `seq` (word, nextState)

decodeWord64BigEndian :: ByteString -> Word64
decodeWord64BigEndian =
  ByteString.foldl'
    (\value byte -> (value `shiftL` 8) .|. fromIntegral byte)
    0

-- ChaCha requires a key and a nonce. Each stream of each run gets a different
-- secret key, so every generator may safely use the same all-zero nonce. An
-- eight-byte nonce makes this library use the original ChaCha format, whose
-- counter is also eight bytes.
chaChaNonce :: ByteString
chaChaNonce = ByteString.replicate 8 0

chaChaRounds :: Int
chaChaRounds = 20
