-- | Turns what happens on the broker into taskwarrior tasks: mail to
-- todo@mogbit.com (its subject is what one would type after @task add@),
-- topics the dashboard announces as failing, and triggers runs announce for
-- the user to send. Adding a task is an event reacting to what caused it.
--
-- A failing topic has one pending task, annotated with the id of each run
-- that failed it, to look up in the dashboard.
--
-- A reaction to every event: reads the event from stdin, as the reactions
-- server gives it.
module Main (main) where

import Control.Events
import Control.Monad (guard, unless, void, when)
import Data.Aeson (FromJSON, Value, eitherDecode, withObject, (.:))
import Data.Aeson.Types (Parser, parseMaybe)
import qualified Data.ByteString.Lazy as LBS
import qualified Data.ByteString.Lazy.Char8 as LBS8
import Data.Foldable (find, for_)
import Data.List (isInfixOf, stripPrefix)
import Data.Maybe (fromMaybe, listToMaybe, mapMaybe)
import Data.Text (Text)
import qualified Data.Text as T
import GHC.Generics (Generic)
import GHC.IO.Handle.Lock (LockMode (..), hLock)
import Network.MQTT.Topic (unTopic)
import System.IO (IOMode (..), withFile)
import System.Process.Typed (proc, readProcessStdout_, runProcess_)

data Occurred = Occurred
  { event    :: EventId
  , start    :: Timed (EvtMsg Value)
  , finished :: Timed EvtDone
  }
  deriving (Generic, FromJSON)

main :: IO ()
main = do
  o :: Occurred <- either fail pure . eitherDecode =<< LBS.getContents
  withConn (script <> "satisago/tasks") \c -> handle c o.event o.start o.finished

handle :: Conn s -> EventId -> Timed (EvtMsg Value) -> Timed EvtDone -> IO ()
handle c e s d = unless ("test/" `T.isPrefixOf` topic) do
  when (topic == "script/mail/received") $
    for_ (s.e.content >>= parseMaybe todo) \subject -> void (add (words subject))
  for_ (T.stripPrefix "dashboard/problem/" topic) \about ->
    pendingOr (elem about . T.words) ["+problem", "--", T.unpack about, "failing"] \t ->
      annotate t (failed <> ": " <> s.e.label)
  for_ (fromMaybe [] d.e.triggers) \t ->
    let task = "Send \"" <> t.triggerLabel <> "\" from " <> T.unpack topic
     in pendingOr (== T.pack task) ["+trigger", "--", task] \_ -> pure ()
  where
    topic = unTopic e.evtTopic
    failed = maybe (show e.correlationId) T.unpack (s.e.content >>= parseMaybe run)
    add args = event_ c "add" (simple ("task add +in " <> unwords args) & reacted ?~ e) \_ -> do
      out <- readProcessStdout_ (proc "task" ("rc.verbose=new-uuid" : "add" : "+in" : args))
      maybe (fail "task add didn't say the new task's uuid") pure . listToMaybe $
        mapMaybe (fmap (takeWhile (/= '.')) . stripPrefix "Created task ") (lines (LBS8.unpack out))
    annotate t n = event_ c "annotate" (simple ("task " <> t <> " annotate " <> n) & reacted ?~ e) \_ ->
      runProcess_ (proc "task" [t, "annotate", "--", n])
    -- The pending task that's the same, else a new one. Locked, as the same
    -- problem is often announced many times at once.
    pendingOr same args k = withFile "/tmp/task-events.lock" AppendMode \h -> do
      hLock h ExclusiveLock
      pending :: [Task] <- either fail pure . eitherDecode =<< readProcessStdout_ (proc "task" ["status:pending", "export"])
      k =<< maybe (add ("project:control-system" : args)) (pure . (.uuid)) (find (same . (.description)) pending)

-- | The subject of a mail to todo@mogbit.com.
todo :: Value -> Parser String
todo = withObject "mail" \o -> do
  recipients <- o .: "to"
  guard ("todo@mogbit.com" `isInfixOf` recipients)
  o .: "subject"

-- | The run that failed, as the dashboard announces a problem.
run :: Value -> Parser Text
run = withObject "problem" (.: "run")

data Task = Task {uuid :: String, description :: Text}
  deriving (Generic, FromJSON)
