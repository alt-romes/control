module Main (main) where

import Data.Aeson
import Data.ByteString.Lazy (fromStrict)
import Data.Graph (components, graphFromEdges)
import Data.Tree (flatten)
import Data.List (sortOn)
import Data.Map (Map, (!))
import Data.Map qualified as Map
import Data.Maybe (fromMaybe)
import Data.Set qualified as Set
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding (encodeUtf8)
import Data.Time
import Network.HTTP.Types
import Network.Wai
import Network.Wai.Handler.Warp (defaultSettings, runSettings, setHost, setPort)
import System.Environment (lookupEnv)
import System.Process.Typed

data Task = Task
  { uuid :: Text
  , desc :: Text
  , project :: Maybe Text
  , status :: Text
  , deps :: [Text]
  , wait :: Maybe Text
  }

instance FromJSON Task where
  parseJSON = withObject "task" \o ->
    Task <$> o .: "uuid" <*> o .: "description" <*> o .:? "project" <*> o .: "status"
      <*> (fromMaybe [] <$> o .:? "depends") <*> o .:? "wait"

data State = Done | Ready | Locked deriving Eq

data Db = Db
  { byId :: Map Text Task
  , depsOf :: Text -> [Text]
  , dependentsOf :: Text -> [Text]
  , now :: Text
  }

main :: IO ()
main = do
  port <- maybe 8765 read <$> lookupEnv "PORT"
  putStrLn ("Serving the tech tree on http://localhost:" <> show port)
  runSettings (setHost "127.0.0.1" (setPort port defaultSettings)) \req respond -> case pathInfo req of
    [] -> do
      html <- page <$> loadDb
      respond (responseLBS status200 [(hContentType, "text/html; charset=utf-8")] (fromStrict (encodeUtf8 html)))
    _ -> respond (responseLBS status404 [] "")

loadDb :: IO Db
loadDb = do
  out <- readProcessStdout_ (proc "task" ["rc.hooks=off", "rc.verbose=nothing", "rc.context=none", "-in", "export"])
  ts <- either fail pure (eitherDecode out)
  t <- getCurrentTime
  let live = Map.fromList [(uuid x, x) | x <- ts, status x `elem` ["pending", "completed"]]
      ds u = filter (`Map.member` live) (deps (live ! u))
      rdeps = Map.fromListWith (++) [(d, [u]) | u <- Map.keys live, d <- ds u]
  pure Db
    { byId = live
    , depsOf = ds
    , dependentsOf = \u -> Map.findWithDefault [] u rdeps
    , now = T.pack (formatTime defaultTimeLocale "%Y%m%dT%H%M%SZ" t)
    }

stateOf :: Db -> Text -> State
stateOf db u
  | done u = Done
  | all done (depsOf db u) = Ready
  | otherwise = Locked
  where done v = status (byId db ! v) == "completed"

isWaiting :: Db -> Task -> Bool
isWaiting db t = status t == "pending" && maybe False (> now db) (wait t)

topProject :: Task -> Text
topProject = T.takeWhile (/= '.') . fromMaybe "unfiled" . project

subProject :: Task -> Text
subProject = T.drop 1 . T.dropWhile (/= '.') . fromMaybe "" . project

-- | The given tasks and everything they transitively depend on.
ancestors :: Db -> [Text] -> [Text]
ancestors db = Set.toList . go Set.empty
  where
    go seen [] = seen
    go seen (u : us)
      | u `Set.member` seen = go seen us
      | otherwise = go (Set.insert u seen) (depsOf db u ++ us)

-- | Per project: the trees leading to its unfinished goals and the actionable tasks without dependencies.
-- A goal is a task nothing depends on with unfinished work leading to it.
projects :: Db -> [(Text, ([[Text]], [Text]))]
projects db = sortOn (\(p, _) -> (p == "unfiled", p)) (Map.toList grouped)
  where
    (g, fromV, _) = graphFromEdges
      [((), u, depsOf db u ++ dependentsOf db u) | u <- Map.keys (byId db)]
    comps = [[u | v <- flatten c, let (_, u, _) = fromV v] | c <- components g]
    pending u = stateOf db u /= Done
    grouped = Map.fromListWith (<>) $
      [(p, ([ancestors db gs], [])) | c@(_ : _ : _) <- comps, (p, gs) <- Map.toList (goalsByProject c)]
        ++ [(topProject t, ([], [u])) | [u] <- comps, pending u, let t = byId db ! u, not (isWaiting db t)]
    goalsByProject c = Map.fromListWith (<>)
      [(topProject (byId db ! u), [u]) | u <- c, null (dependentsOf db u), any pending (ancestors db [u])]

cardW, cardH, gapX, gapY, pad :: Double
cardW = 232
cardH = 76
gapX = 20
gapY = 44
pad = 16

-- | Layered layout with every goal on the bottom row and each task above everything that depends on it.
layout :: Db -> [Text] -> (Map Text (Double, Double), Double, Double)
layout db us = (Map.mapWithKey (\u x -> (x - minX + pad, fromIntegral (row u) * (cardH + gapY) + pad)) xs, maxX - minX + cardW + 2 * pad, fromIntegral (maxL + 1) * (cardH + gapY) - gapY + 2 * pad)
  where
    step = cardW + gapX
    level = Map.fromList [(u, lvl u) | u <- us]
    lvl u = case dependentsOf db u of
      [] -> 0 :: Int
      vs -> 1 + maximum (map (level !) vs)
    maxL = maximum level
    row u = maxL - level ! u
    rows = [[u | u <- us, row u == r] | r <- [0 .. maxL]]
    xs0 = Map.fromList [(u, (fromIntegral i - fromIntegral (length r - 1) / 2) * step) | r <- rows, (i, u) <- zip [0 :: Int ..] r]
    xs = iterate sweep xs0 !! 16
    sweep m = foldl (place (dependentsOf db)) (foldl (place (depsOf db)) m rows) (reverse rows)
    place nbrs m r = Map.union (Map.fromList (zip (map fst wanted) (spread (map snd wanted)))) m
      where
        wanted = sortOn (\(u, x) -> (x, m ! u)) [(u, target u) | u <- r]
        target u = case nbrs u of
          [] -> m ! u
          vs -> sum (map (m !) vs) / fromIntegral (length vs)
    spread ds = map (+ (sum ds - sum ps) / fromIntegral (length ds)) ps
      where ps = drop 1 (scanl (\p d -> max d (p + step)) (-1 / 0) ds)
    minX = minimum xs
    maxX = maximum xs

esc :: Text -> Text
esc = T.concatMap \case
  '<' -> "&lt;"
  '>' -> "&gt;"
  '&' -> "&amp;"
  '"' -> "&quot;"
  '\'' -> "&#39;"
  c -> T.singleton c

tshow :: Show a => a -> Text
tshow = T.pack . show

px :: Double -> Text
px d = tshow (round d :: Int) <> "px"

icon :: Text -> Text
icon name = "<svg class=\"ic\" viewBox=\"0 0 24 24\" aria-hidden=\"true\">" <> shape <> "</svg>"
  where
    shape = case name of
      "check" -> "<path d=\"M6 12.5l4 4L18 8\"/>"
      "locked" -> "<path d=\"M8.5 11V8.5a3.5 3.5 0 0 1 7 0V11\"/><rect class=\"f\" x=\"7\" y=\"11\" width=\"10\" height=\"8\" rx=\"1.5\"/>"
      "hourglass" -> "<path d=\"M7 3h10M7 21h10M8 3v3l4 6 4-6V3M8 21v-3l4-6 4 6v3\"/>"
      _ -> ""

stateClass :: State -> Text
stateClass = \case Done -> "done"; Ready -> "ready"; Locked -> "locked"

card :: Db -> Text -> Maybe Text -> Text -> Text
card db owner style u =
  "<div class=\"card " <> stateClass st <> (if waiting then " waiting" else "")
    <> "\" data-uuid=\"" <> u <> "\"" <> maybe "" (\s -> " style=\"" <> s <> "\"") style
    <> " title=\"" <> esc (desc t) <> "\n\n" <> u <> "\">"
    <> "<span class=\"box\">" <> (case st of Done -> icon "check"; Locked -> icon "locked"; Ready -> "") <> "</span>"
    <> "<div class=\"body\"><div class=\"desc\">" <> esc (desc t) <> "</div>"
    <> (if waiting || not (T.null tag) then "<div class=\"meta\">" <> (if waiting then icon "hourglass" else "") <> esc tag <> "</div>" else "")
    <> "</div></div>"
  where
    t = byId db ! u
    st = stateOf db u
    waiting = isWaiting db t
    tag
      | topProject t /= owner = fromMaybe "" (project t)
      | otherwise = subProject t

tree :: Db -> Text -> [Text] -> Text
tree db0 owner us =
  "<section class=\"tree\"><div class=\"tree-head\">"
    <> "<div class=\"name\">" <> esc name <> "</div>"
    <> "<div class=\"progress\"><div class=\"bar\"><i style=\"width:" <> tshow pct <> "%\"></i></div>"
    <> "<span>" <> tshow nDone <> " of " <> tshow (length us) <> "</span></div>"
    <> "</div>"
    <> "<div class=\"canvas\" style=\"width:" <> px w <> ";height:" <> px h <> "\">"
    <> "<svg class=\"edges\" width=\"" <> tshow w <> "\" height=\"" <> tshow h <> "\">" <> T.concat edges <> "</svg>"
    <> T.concat [card db owner (Just (pos u)) u | u <- us]
    <> "</div></section>"
  where
    db = db0 {dependentsOf = filter (`Set.member` Set.fromList us) . dependentsOf db0}
    (ps, w, h) = layout db us
    sink = head [u | u <- us, null (dependentsOf db u)]
    name = desc (byId db ! sink)
    nDone = length (filter ((== Done) . stateOf db) us)
    pct = 100 * nDone `div` length us
    pos u = let (x, y) = ps ! u in "left:" <> px x <> ";top:" <> px y
    edges =
      [ "<path class=\"" <> edgeClass a b <> "\" data-from=\"" <> a <> "\" data-to=\"" <> b <> "\" d=\"" <> d <> "\"/>"
      | b <- us, a <- depsOf db b
      , let (ax, ay) = ps ! a
            (bx, by) = ps ! b
            (x1, y1) = (ax + cardW / 2, ay + cardH)
            (x2, y2) = (bx + cardW / 2, by)
            dy = max 20 ((y2 - y1) / 2)
            d = "M" <> tshow x1 <> " " <> tshow y1 <> " C" <> tshow x1 <> " " <> tshow (y1 + dy) <> " " <> tshow x2 <> " " <> tshow (y2 - dy) <> " " <> tshow x2 <> " " <> tshow y2
      ]
    edgeClass a b = case (stateOf db a, stateOf db b) of
      (Done, Done) -> "e spent"
      (Done, _) -> "e lit"
      _ -> "e dim"

projectSection :: Db -> (Text, ([[Text]], [Text])) -> Text
projectSection db (p, (trees, loose)) =
  "<article class=\"project\" id=\"p-" <> esc p <> "\"><header><h2>" <> esc p <> "</h2>"
    <> stats [count Ready, count Locked, count Done]
    <> "</header><div class=\"board\">"
    <> T.concat (map (tree db p) (sortOn (negate . length) trees))
    <> (if null loose then "" else "<section class=\"standalone\"><div class=\"tree-head\"><div class=\"name\">Standalone</div></div>"
         <> "<div class=\"loose\" style=\"grid-template-rows:repeat(" <> tshow (min 5 (length loose)) <> ",auto)\">" <> T.concat (map (card db p Nothing) loose) <> "</div></section>")
    <> "</div></article>"
  where
    us = concat trees <> loose
    count s = length (filter ((== s) . stateOf db) us)

stats :: [Int] -> Text
stats ns = "<div class=\"stats\">" <> T.concat
  [ "<span class=\"stat " <> cls <> "\"><i></i>" <> tshow n <> " " <> label <> "</span>"
  | (n, cls, label) <- zip3 ns ["ready", "locked", "done"] ["ready", "blocked", "done"], n > 0
  ] <> "</div>"

page :: Db -> Text
page db = T.concat
  [ "<!doctype html><html lang=\"en\"><head><meta charset=\"utf-8\"><meta name=\"viewport\" content=\"width=device-width,initial-scale=1\">"
  , "<title>Satisago Tech Tree</title>"
  , "<style>", css, "</style></head><body>"
  , "<div class=\"top\"><div><div class=\"kicker\">satis + agō</div><h1>Tech Tree</h1></div>"
  , stats [count Ready, count Locked, count Done]
  , "</div><nav>", T.concat ["<a href=\"#p-" <> esc p <> "\">" <> esc p <> "</a>" | (p, _) <- ps], "</nav><main>"
  , T.concat (map (projectSection db) ps)
  , "</main><div id=\"toast\"></div><script>", js, "</script></body></html>"
  ]
  where
    ps = projects db
    shown = Set.toList (Set.fromList (concat [concat ts <> l | (_, (ts, l)) <- ps]))
    count s = length (filter ((== s) . stateOf db) shown)

css :: Text
css = T.unlines
  [ ":root{color-scheme:light;--bg:#f3f4f8;--text:#1d1d1f;--muted:#86868b;--faint:#c7c7cc;--accent:#2f7cf6;--accent2:#8b5cf6"
  , ";--glass:rgba(255,255,255,.55);--glass-edge:rgba(255,255,255,.8);--card:rgba(255,255,255,.92);--card-dim:#f6f7fa"
  , ";--shadow:0 1px 2px rgba(20,30,60,.06),0 8px 24px -10px rgba(20,30,60,.18);--line:rgba(60,70,100,.22)"
  , ";--blobs:radial-gradient(40vw 40vw at 8% 0%,#c9dcff,transparent 70%),radial-gradient(36vw 36vw at 95% 15%,#f3d4ff,transparent 70%),radial-gradient(44vw 44vw at 60% 100%,#cff5ec,transparent 70%)}"
  , "@media (prefers-color-scheme:dark){:root{color-scheme:dark;--bg:#0f1014;--text:#f2f2f5;--muted:#8e8e96;--faint:#4a4a52;--accent:#4b8dff;--accent2:#a17bff"
  , ";--glass:rgba(32,34,42,.55);--glass-edge:rgba(255,255,255,.08);--card:rgba(44,46,56,.92);--card-dim:#24262e"
  , ";--shadow:0 1px 2px rgba(0,0,0,.3),0 10px 28px -10px rgba(0,0,0,.6);--line:rgba(200,205,230,.2)"
  , ";--blobs:radial-gradient(40vw 40vw at 8% 0%,#1d2f5c,transparent 70%),radial-gradient(36vw 36vw at 95% 15%,#3a1f52,transparent 70%),radial-gradient(44vw 44vw at 60% 100%,#123a36,transparent 70%)}}"
  , "*{box-sizing:border-box}"
  , "html{scroll-behavior:smooth}"
  , "body{margin:0;min-height:100vh;background:var(--bg);color:var(--text);font:400 14px/1.35 -apple-system,BlinkMacSystemFont,'SF Pro Text','Inter',system-ui,sans-serif;-webkit-font-smoothing:antialiased}"
  , "body::before{content:'';position:fixed;inset:0;z-index:-1;background:var(--blobs);pointer-events:none}"
  , ".top{max-width:1200px;margin:0 auto;padding:44px 28px 16px;display:flex;align-items:flex-end;justify-content:space-between;gap:16px;flex-wrap:wrap}"
  , ".kicker{font-size:13px;color:var(--muted)}"
  , "h1{margin:2px 0 0;font-size:28px;font-weight:700;letter-spacing:-.02em}"
  , ".stats{display:flex;gap:14px;font-size:12px;color:var(--muted)}"
  , ".stat{display:flex;align-items:center;gap:6px}.stat i{width:7px;height:7px;border-radius:50%;background:var(--faint)}"
  , ".stat.ready i{background:var(--accent)}.stat.done i{background:linear-gradient(135deg,var(--accent),var(--accent2))}"
  , "nav{position:sticky;top:10px;z-index:5;max-width:1200px;margin:0 auto;padding:0 28px}"
  , "nav{display:flex;gap:2px;flex-wrap:wrap}"
  , "nav a{padding:5px 11px;border-radius:8px;color:var(--muted);font-size:13px;font-weight:500;text-decoration:none;transition:background .15s,color .15s}"
  , "nav a:hover{color:var(--text);background:var(--glass);backdrop-filter:blur(20px)}"
  , "main{max-width:1200px;margin:0 auto;padding:20px 28px 96px}"
  , ".project{margin:0 0 22px;scroll-margin-top:60px;border:1px solid var(--glass-edge);border-radius:20px;background:var(--glass);backdrop-filter:blur(24px) saturate(160%);-webkit-backdrop-filter:blur(24px) saturate(160%);box-shadow:var(--shadow);overflow:hidden}"
  , ".project>header{display:flex;align-items:center;gap:16px;padding:14px 14px 0 22px}"
  , "h2{margin:0;font-size:19px;font-weight:650;letter-spacing:-.01em}"
  , ".board{display:flex;align-items:flex-start;gap:28px;padding:10px 12px 12px;max-height:80vh;overflow:auto;cursor:grab;user-select:none;scrollbar-width:thin;scrollbar-color:var(--line) transparent}"
  , ".tree,.standalone{flex:none;display:flex;flex-direction:column}"
  , ".tree-head{width:0;min-width:100%;display:flex;align-items:center;gap:10px;min-height:34px;padding:0 10px 0 16px}"
  , ".name{min-width:0;flex:1;font-size:13px;font-weight:600;line-height:1.25;display:-webkit-box;-webkit-line-clamp:2;-webkit-box-orient:vertical;overflow:hidden}"
  , ".standalone .tree-head{min-width:232px}.standalone .name{color:var(--muted);font-size:11px;letter-spacing:.06em;text-transform:uppercase}"
  , ".progress{display:flex;align-items:center;gap:8px;flex:none;font-size:11px;color:var(--muted);font-variant-numeric:tabular-nums}"
  , ".bar{width:56px;height:4px;border-radius:4px;background:var(--line);overflow:hidden}"
  , ".bar i{display:block;height:100%;border-radius:4px;background:linear-gradient(90deg,var(--accent),var(--accent2))}"
  , ".canvas{position:relative;flex:none}"
  , ".edges{position:absolute;inset:0;overflow:visible}"
  , ".e{fill:none;stroke:var(--line);stroke-width:1.5;stroke-linecap:round;transition:opacity .2s}"
  , ".e.lit{stroke:var(--accent);stroke-width:2}"
  , ".e.dim{stroke-dasharray:3 5}"
  , ".card{position:absolute;width:232px;height:76px;display:flex;align-items:flex-start;gap:10px;padding:12px 14px 12px 12px;border:1px solid var(--glass-edge);border-radius:12px;background:var(--card);box-shadow:var(--shadow);cursor:pointer;transition:opacity .2s,box-shadow .2s}"
  , ".card:hover{box-shadow:0 0 0 2px var(--accent),var(--shadow)}"
  , ".box{flex:none;display:grid;place-items:center;width:18px;height:18px;margin-top:0;border-radius:50%;border:1.5px solid var(--accent);color:#fff}"
  , ".box .ic{width:14px;height:14px}"
  , ".ic{fill:none;stroke:currentColor;stroke-width:2.2;stroke-linecap:round;stroke-linejoin:round}.ic .f{fill:currentColor;stroke:none}"
  , ".body{min-width:0;flex:1}"
  , ".desc{font-size:13px;font-weight:500;line-height:1.3;display:-webkit-box;-webkit-line-clamp:2;-webkit-box-orient:vertical;overflow:hidden}"
  , ".meta{display:flex;align-items:center;gap:4px;margin-top:3px;font-size:11px;color:var(--muted);white-space:nowrap;overflow:hidden;text-overflow:ellipsis}"
  , ".meta .ic{flex:none;width:11px;height:11px;stroke-width:2}"
  , ".card.locked{background:var(--card-dim);box-shadow:none;color:var(--muted)}"
  , ".card.locked:hover{box-shadow:0 0 0 2px var(--faint)}"
  , ".card.locked .box{border:1.5px dashed var(--faint);color:var(--muted)}.card.locked .box .ic{width:12px;height:12px}"
  , ".card.done{background:var(--card-dim);box-shadow:none;color:var(--muted)}"
  , ".card.done .box{border:0;background:linear-gradient(135deg,var(--accent),var(--accent2))}"
  , ".card.done .desc{text-decoration:line-through;text-decoration-color:var(--faint)}"
  , ".card.waiting .body{opacity:.6}"
  , ".canvas.focus .card:not(.hl){opacity:.3}.canvas.focus .e:not(.hl){opacity:.15}"
  , ".loose{display:grid;grid-auto-flow:column;grid-auto-columns:232px;gap:10px;padding:16px}"
  , ".loose .card{position:relative;width:auto}"
  , "#toast{position:fixed;left:50%;bottom:28px;transform:translate(-50%,12px);opacity:0;padding:8px 16px;border-radius:12px;background:rgba(30,30,35,.82);backdrop-filter:blur(20px);-webkit-backdrop-filter:blur(20px);color:#fff;font-size:13px;font-weight:500;transition:.2s;pointer-events:none}"
  , "#toast.on{opacity:1;transform:translate(-50%,0)}"
  , "@media (max-width:640px){.top,nav,main{padding-left:16px;padding-right:16px}}"
  ]

js :: Text
js = T.unlines
  [ "const toast=document.getElementById('toast');"
  , "const say=t=>{toast.textContent=t;toast.classList.add('on');clearTimeout(toast.h);toast.h=setTimeout(()=>toast.classList.remove('on'),1600)};"
  , "document.addEventListener('click',e=>{const c=e.target.closest('[data-uuid]');if(!c||c.closest('.board')?.moved)return;"
  , "const u=c.dataset.uuid.slice(0,8);navigator.clipboard.writeText(u);say('Copied '+u)});"
  , "document.querySelectorAll('.canvas').forEach(cv=>{"
  , "const es=[...cv.querySelectorAll('.e')],cs=[...cv.querySelectorAll('.card')];"
  , "cs.forEach(c=>c.addEventListener('mouseenter',()=>{const seen=new Set([c.dataset.uuid]),todo=[c.dataset.uuid];"
  , "while(todo.length){const u=todo.pop();es.forEach(e=>{if(e.dataset.from===u&&!seen.has(e.dataset.to)){seen.add(e.dataset.to);todo.push(e.dataset.to)}})}"
  , "es.forEach(e=>e.classList.toggle('hl',seen.has(e.dataset.from)));cs.forEach(d=>d.classList.toggle('hl',seen.has(d.dataset.uuid)));cv.classList.add('focus')}));"
  , "cv.addEventListener('mouseleave',()=>cv.classList.remove('focus'))});"
  , "document.querySelectorAll('.board').forEach(s=>{let p=null;"
  , "s.addEventListener('pointerdown',e=>{p=[e.clientX,e.clientY,s.scrollLeft,s.scrollTop];s.moved=false});"
  , "addEventListener('pointermove',e=>{if(!p)return;const dx=e.clientX-p[0],dy=e.clientY-p[1];if(Math.hypot(dx,dy)>4)s.moved=true;s.scrollLeft=p[2]-dx;s.scrollTop=p[3]-dy});"
  , "addEventListener('pointerup',()=>{p=null})});"
  ]
