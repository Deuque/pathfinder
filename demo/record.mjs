// Records the Pathfinder demo video with no human in the loop: Playwright
// drives the app, a text-to-speech model reads the narration, ffmpeg joins them.
//
//   APP_URL     the app with a working model (default http://localhost:4000)
//   RULES_URL   the same app started with LLM_MODE=fail (default http://localhost:4001)
//   TTS         kokoro (local, default), gemini (needs GEMINI_API_KEY) or say (macOS)
//   VOICE       the voice for that engine (defaults: af_heart, Aoede, Samantha)
//
//   node record.mjs            record the video
//   node record.mjs --sample   only read the first lines aloud, to compare voices
//   node record.mjs --narrate  only read every line aloud, then stop
//
// Spoken lines are kept in demo/voice/, keyed by engine, voice and text, so a
// re-take reuses them: Gemini needs its key only when a line is new.
//
// Output in demo/out/: pathfinder-demo.mp4 and pathfinder-demo.srt (captions).

import {chromium} from "playwright"
import {execFileSync} from "node:child_process"
import crypto from "node:crypto"
import fs from "node:fs"
import path from "node:path"

const APP = process.env.APP_URL || "http://localhost:4000"
const RULES = process.env.RULES_URL || "http://localhost:4001"
const TTS = process.env.TTS || "kokoro"
const VOICE = process.env.VOICE || {kokoro: "af_heart", gemini: "Aoede", say: "Samantha"}[TTS]
const HERE = path.dirname(new URL(import.meta.url).pathname)
const OUT = path.join(HERE, "out")
const SAMPLE = process.argv.includes("--sample")
const NARRATE = process.argv.includes("--narrate")
const VOICE_DIR = path.join(HERE, "voice", `${TTS}-${VOICE}`)
const SIZE = {width: 1440, height: 900}

const CV = `Junior developer, 2 years. Built internal tools with JavaScript and Node.js, \
small Express APIs, and reports in SQL on PostgreSQL. Use Git every day and have tried Docker.`

const PREREQUISITES = [
  ["Spring Boot", "Java"], ["Express.js", "Node.js"], ["Nest.js", "Node.js"], ["Next.js", "React.js"],
  ["Kubernetes", "Docker"], ["Django", "Python"], ["FastAPI", "Python"], ["Flask", "Python"],
  ["Laravel", "PHP"], ["Redis", "NoSQL"], ["Microservices", "API"], ["TypeScript", "JavaScript"],
]

let profileUrl

const scenes = [
  {
    label: "Pathfinder · a personal learning path",
    say: "Meet Pathfinder. Tell it what you know and where you're going, and it maps the way, twenty minutes a day.",
    hold: 0.3,
    run: async (page) => {
      await go(page, APP)
      await cue(page, "it maps the way")
      await hover(page, page.locator("#profile-form input"))
    },
  },
  {
    label: "1 · What Alex knows, read from a CV",
    say: "Let's set up Alex. Rather than hunting through a hundred skills, Alex just pastes a CV. A GitHub link works too. The AI picks out the skills, with a level, and the evidence for each one.",
    run: async (page) => {
      await type(page, page.locator("#profile-form input"), "Alex")
      await click(page, page.locator("#create-profile"))
      await page.waitForSelector("#setup-skills")
      profileUrl = page.url()
      await caption(page)
      await cue(page, "Alex just pastes")
      await click(page, page.locator("#import-tab-cv"))
      await page.locator("#cv-text").fill(CV)
      await cue(page, "A GitHub link")
      await hover(page, page.locator("#import-tab-github"))
      await cue(page, "The AI picks out")
      await click(page, page.locator("#cv-import"))
      await page.waitForSelector("#import-review", {timeout: 60_000})
      await page.locator("#import-review").scrollIntoViewIfNeeded()
      await cue(page, "the evidence")
      await hover(page, page.locator("#import-review li").first())
    },
  },
  {
    label: "Alex reviews the suggestions before saving",
    say: "Every suggestion is checked against a fixed skill graph, so nothing gets made up. Alex tweaks one level, and adds the rest.",
    run: async (page) => {
      const levels = page.locator("#import-review select")
      await cue(page, "Alex tweaks")
      await hover(page, levels.last())
      await levels.last().selectOption("2")
      await cue(page, "adds the rest")
      await click(page, page.locator("#import-add"))
      await page.waitForSelector("#known-skills li[id^='skill-']")
      await page.locator("#known-skills").scrollIntoViewIfNeeded()
    },
  },
  {
    label: "2 · The goal, in plain words",
    say: "Now the goal, in plain words. The AI turns it into target skills, again, only from the graph.",
    run: async (page) => {
      await click(page, page.locator("#setup-next"))
      await type(page, page.locator("#goal-text"), "Backend developer at a fintech, building REST APIs with Java and Spring Boot")
      await click(page, page.locator("#interpret-goal"))
      await page.waitForSelector("#interpretation", {timeout: 60_000})
      await page.locator("#interpretation").scrollIntoViewIfNeeded()
      await hover(page, page.locator("#interpretation"))
    },
  },
  {
    label: "3 · The gap: only what's missing",
    say: "Here's the gap. Just what's missing, plus anything those skills depend on. What Alex already knows is covered, and anything unwanted can be skipped.",
    run: async (page) => {
      await click(page, page.locator("#save-goal"))
      await page.waitForSelector("#gap-missing")
      await page.locator("#gap-missing").scrollIntoViewIfNeeded()
      await cue(page, "plus anything")
      await hover(page, page.locator("#gap-missing li").filter({hasText: "Prerequisite"}).first())
      await cue(page, "already knows")
      if (await page.locator("#gap-covered").count()) await hover(page, page.locator("#gap-covered"))
      await cue(page, "can be skipped")
      await hover(page, page.locator("[id^='gap-remove-']").last())
    },
  },
  {
    label: "4 · The learning path, as a route",
    say: "And here's the learning path, drawn as a route. Numbered stops, in prerequisite order, from Alex all the way to the goal.",
    run: async (page) => {
      await click(page, page.locator("#plan-path"))
      await page.waitForSelector("#dashboard")
      await page.locator("#skill-map").scrollIntoViewIfNeeded()
      await page.waitForTimeout(3000)
    },
  },
  {
    label: "The AI coach: 20-minute sessions",
    say: "The AI coach breaks each step into twenty-minute sessions, each with a concrete task, and a quick self-check.",
    run: async (page) => {
      await page.evaluate(() => window.scrollTo({top: 0, behavior: "smooth"}))
      await click(page, page.locator("#plan-sessions"))
      await page.waitForSelector("#next-session", {timeout: 60_000})
      await cue(page, "a concrete task")
      await hover(page, page.locator("#next-session"))
    },
  },
  {
    label: "5 · Progress",
    say: "Alex does today's session, and checks it off. Finish a whole step, and its stop turns green. The map moves on to what's next.",
    run: async (page) => {
      await cue(page, "checks it off")
      await click(page, page.locator("#complete-today"))
      await cue(page, "Finish a whole step")
      await click(page, page.locator("#open-today-step"))
      await page.waitForSelector("#complete-step")
      await click(page, page.locator("#complete-step"))
      await page.waitForTimeout(800)
      await click(page, page.locator("#close-step"))
      await page.locator("#skill-map").scrollIntoViewIfNeeded()
      await cue(page, "The map moves on")
      await page.waitForTimeout(1500)
    },
  },
  {
    label: "Re-plan: Alex drops a skill",
    say: "Change of plans? Alex drops a skill they don't need. The path is re-planned, finished work is kept, and a short note explains exactly what changed.",
    run: async (page) => {
      await page.evaluate(() => window.scrollTo({top: 0, behavior: "smooth"}))
      await click(page, page.locator("#open-editor"))
      await cue(page, "Alex drops")
      const unwanted = page
        .locator("#editor #gap-missing > li")
        .filter({hasText: "REST API"})
        .locator("[id^='gap-remove-']")
      await click(page, unwanted)
      await cue(page, "The path is re-planned")
      await click(page, page.locator("#close-editor"))
      await page.waitForSelector("#what-changed")
      await cue(page, "a short note", 0.6)
      await caption(page, "REST API is gone, and so is API, which only it needed")
      await spotlight(page, page.locator("#what-changed"), 3000)
    },
  },
  {
    label: "4 days later…",
    before: async (page) => {
      await caption(page, "Dark mode")
      await page.evaluate(() => window.scrollTo({top: 0, behavior: "smooth"}))
      await click(page, page.locator("button[data-phx-theme='dark']"))
      await page.addInitScript(() => localStorage.setItem("phx:theme", "dark"))
      await page.waitForTimeout(600)
    },
    say: "Life gets busy. Say Alex disappears for four days. Nothing goes overdue. The plan slides forward, starts with a quick recap, and eases back in with a shorter session.",
    run: async (page) => {
      await caption(page, "")
      await cue(page, "Nothing goes overdue")
      const later = new Date(Date.now() + 4 * 86_400_000).toISOString().slice(0, 10)
      await go(page, `${profileUrl}?today=${later}`)
      await page.waitForSelector("#recap")
      await cue(page, "starts with a quick recap", 0.3)
      await spotlight(page, page.locator("#recap"), 3000)
    },
  },
  {
    label: "Reorder: Spring Boot moved before Java, which it needs",
    say: "Disagree with the order? Move a step. If that breaks a prerequisite, the coach pushes back, and explains why.",
    hold: 2.5,
    run: async (page) => {
      await page.locator("#skill-map").scrollIntoViewIfNeeded()
      await click(page, page.locator("#reorder-from-map"))
      await page.waitForSelector("#steps")
      await cue(page, "Move a step")
      await dragStepUp(page)
      await page.waitForSelector("#debate p", {timeout: 60_000})
      await page.locator("#debate").scrollIntoViewIfNeeded()
      await cue(page, "the coach pushes back", 0.3)
      await caption(page, "The coach says no: Spring Boot needs Java first")
      await spotlight(page, page.locator("#debate"), 3500)
    },
  },
  {
    label: "Back to today, with the AI switched off on purpose (LLM_MODE=fail)",
    say: "Now, what if the AI fails? This is the same app, with every AI call forced to fail. Ask for suggestions, and simple rules step in. The screen says so, and nothing breaks.",
    run: async (page) => {
      await go(page, profileUrl.replace(APP, RULES))
      await page.waitForSelector("#dashboard")
      await click(page, page.locator("#open-editor"))
      const goal = page.locator("#goal-text")
      await goal.scrollIntoViewIfNeeded()
      await goal.fill("")
      await type(page, goal, "Frontend developer")
      await cue(page, "Ask for suggestions")
      await click(page, page.locator("#interpret-goal"))
      await page.waitForSelector("#interpretation-source")
      await cue(page, "simple rules step in", 0.3)
      await caption(page, "No AI: built-in rules picked these skills instead")
      await spotlight(page, page.locator("#draft-targets"), 2600)
      await cue(page, "The screen says so", 0.3)
      await caption(page, "The \u201cRules\u201d label tells you the AI wasn't used")
      await spotlight(page, page.locator("#interpretation-source"), 2600)
    },
  },
  {
    label: "Session planning falls back to rules too",
    say: "A timeout, an invalid answer that fails its one retry, a missing API key, or repeated failures that trip the circuit breaker: each one ends on rules like these, never on an error.",
    run: async (page) => {
      await click(page, page.locator("#close-editor"))
      await page.evaluate(() => window.scrollTo({top: 0, behavior: "smooth"}))
      await click(page, page.locator("#plan-sessions"))
      await page.waitForSelector("#coaching-source")
      await cue(page, "each one ends on rules", 0.6)
      await spotlight(page, page.locator("#sessions").locator("xpath=.."), 3000)
    },
  },
  {
    label: "Pathfinder · Elixir + Phoenix LiveView",
    say: "That's Pathfinder. Elixir, Phoenix LiveView, and an AI coach that can't make things up. Thanks for watching.",
    run: async (page) => {
      await go(page, profileUrl)
      await page.waitForSelector("#dashboard")
      await page.locator("#skill-map").scrollIntoViewIfNeeded()
    },
  },
]

// The scene being recorded, so actions can wait for the words that describe them.
let current = {at: 0, length: 0, text: "", label: ""}
let start = 0

// Waits until the narration nearly reaches `phrase` (estimated by its position in
// the line), leaving `lead` seconds for the cursor to get there first.
const VOICE_DELAY = 0.8

async function cue(page, phrase, lead = 1.2) {
  const index = current.text.indexOf(phrase)
  if (index < 0) throw new Error(`"${phrase}" is not in: ${current.text}`)
  const due = current.at + (index / current.text.length) * current.length - lead
  const wait = due - (Date.now() - start) / 1000
  if (wait > 0) await page.waitForTimeout(wait * 1000)
}

// Dims the page around one element for a moment.
async function spotlight(page, locator, ms = 2500) {
  await locator.scrollIntoViewIfNeeded()
  await locator.evaluate((el) => {
    el.dataset.demoStyle = el.getAttribute("style") || ""
    el.style.position = getComputedStyle(el).position === "static" ? "relative" : el.style.position
    el.style.zIndex = "2147483000"
    el.style.borderRadius = "12px"
    el.style.transition = "box-shadow .35s"
    el.style.boxShadow = "0 0 0 4px #ec4899, 0 0 0 100vmax rgba(8,8,24,.6)"
  })
  await page.waitForTimeout(ms)
  await locator.evaluate((el) => el.setAttribute("style", el.dataset.demoStyle))
}

async function go(page, url) {
  await page.goto(url)
  await caption(page)
}

// A label at the bottom of the screen saying what the scene shows.
async function caption(page, text = current.label) {
  await page.evaluate((text) => {
    let box = document.getElementById("demo-caption")
    if (!box) {
      box = document.createElement("div")
      box.id = "demo-caption"
      box.style.cssText =
        "position:fixed;left:50%;top:12px;transform:translateX(-50%);z-index:2147483646;padding:9px 20px;" +
        "border-radius:999px;background:linear-gradient(90deg,#6366f1,#ec4899);color:#fff;font:600 17px/1.2 system-ui,sans-serif;" +
        "box-shadow:0 10px 30px rgba(0,0,0,.35);transition:opacity .3s;pointer-events:none;white-space:nowrap"
      document.body.appendChild(box)
    }
    box.textContent = text
    box.style.opacity = text ? "1" : "0"
  }, text)
}

async function dragStepUp(page) {
  const handle = (await stepToMoveUp(page)).locator("xpath=ancestor::li[1]").locator("[data-drag-handle]")
  const row = handle.locator("xpath=ancestor::li[1]")
  const above = row.locator("xpath=preceding-sibling::li[1]")
  await hover(page, handle)
  const from = await handle.boundingBox()
  const to = await above.boundingBox()
  await page.mouse.down()
  await page.mouse.move(from.x + from.width / 2, from.y - 10, {steps: 15})
  await page.mouse.move(from.x + from.width / 2, to.y + 8, {steps: 60})
  await page.waitForTimeout(700)
  await page.mouse.up()
}

async function stepToMoveUp(page) {
  const names = await page.locator("#steps > li").allInnerTexts()
  for (let i = 1; i < names.length; i++) {
    for (const [child, parent] of PREREQUISITES) {
      if (names[i].includes(child) && names[i - 1].includes(parent)) {
        return page.locator("#steps > li").nth(i).locator("[id^='move-up-']")
      }
    }
  }
  console.log("no prerequisite pair found; moving step 2 up")
  return page.locator("#steps > li").nth(1).locator("[id^='move-up-']")
}

// A visible cursor, so viewers can follow the clicks.
const CURSOR = () => {
  const dot = document.createElement("div")
  dot.style.cssText =
    "position:fixed;z-index:2147483647;width:22px;height:22px;margin:-11px 0 0 -11px;border-radius:50%;" +
    "background:rgba(236,72,153,.35);border:2px solid #ec4899;pointer-events:none;transition:transform .12s;left:-50px;top:-50px"
  addEventListener("mousemove", (e) => {
    dot.style.left = e.clientX + "px"
    dot.style.top = e.clientY + "px"
  })
  addEventListener("mousedown", () => (dot.style.transform = "scale(.6)"))
  addEventListener("mouseup", () => (dot.style.transform = "scale(1)"))
  addEventListener("DOMContentLoaded", () => document.body.appendChild(dot))
}

async function hover(page, locator) {
  await locator.scrollIntoViewIfNeeded()
  const box = await locator.boundingBox()
  if (box) await page.mouse.move(box.x + box.width / 2, box.y + box.height / 2, {steps: 35})
  await page.waitForTimeout(350)
}

async function click(page, locator) {
  await hover(page, locator)
  await locator.evaluate((el) =>
    el.animate([{boxShadow: "0 0 0 0 rgba(236,72,153,.7)"}, {boxShadow: "0 0 0 10px rgba(236,72,153,0)"}], {duration: 600}),
  )
  await page.waitForTimeout(450)
  await locator.click()
  await page.waitForTimeout(500)
}

async function type(page, locator, text) {
  await click(page, locator)
  await locator.pressSequentially(text, {delay: 25})
}

async function speak(text) {
  fs.mkdirSync(VOICE_DIR, {recursive: true})
  const hash = crypto.createHash("sha1").update(text).digest("hex").slice(0, 12)
  const file = path.join(VOICE_DIR, hash)
  if (fs.existsSync(`${file}.wav`)) return `${file}.wav`

  if (TTS === "say") {
    execFileSync("say", ["-v", VOICE, "-r", "178", "-o", `${file}.aiff`, text])
    execFileSync("ffmpeg", ["-y", "-loglevel", "error", "-i", `${file}.aiff`, `${file}.wav`])
  } else if (TTS === "kokoro") {
    const python = path.join(HERE, ".venv", "bin", "python")
    execFileSync(python, [path.join(HERE, "tts_kokoro.py"), VOICE, "1.0", `${file}.wav`, text])
  } else if (TTS === "gemini") {
    const pcm = await gemini(text)
    fs.writeFileSync(`${file}.pcm`, pcm)
    execFileSync("ffmpeg", ["-y", "-loglevel", "error", "-f", "s16le", "-ar", "24000", "-ac", "1", "-i", `${file}.pcm`, `${file}.wav`])
  } else {
    throw new Error(`TTS must be kokoro, gemini or say, got ${TTS}`)
  }
  return `${file}.wav`
}

const GEMINI_API = "https://generativelanguage.googleapis.com/v1beta"
let geminiModel = process.env.GEMINI_TTS_MODEL

// Picks the newest Flash text-to-speech model the key can use.
async function geminiTtsModel(key) {
  const response = await fetch(`${GEMINI_API}/models?pageSize=1000`, {headers: {"x-goog-api-key": key}})
  const names = ((await response.json()).models || []).map((model) => model.name.replace("models/", ""))
  const tts = names.filter((name) => name.includes("tts"))
  const pick = tts.filter((name) => name.includes("flash") && !name.includes("lite")).sort().reverse()[0] || tts[0]
  if (!pick) throw new Error(`no text-to-speech model available to this key; models: ${names.join(", ")}`)
  console.log(`gemini voice model: ${pick} (available: ${tts.join(", ")})`)
  return pick
}

async function gemini(text) {
  const key = process.env.GEMINI_API_KEY
  if (!key) throw new Error("TTS=gemini needs GEMINI_API_KEY")
  geminiModel ||= await geminiTtsModel(key)

  const body = {
    contents: [{parts: [{text: text}]}],
    generationConfig: {
      responseModalities: ["AUDIO"],
      speechConfig: {voiceConfig: {prebuiltVoiceConfig: {voiceName: VOICE}}},
    },
  }

  for (let attempt = 1; ; attempt++) {
    const response = await fetch(`${GEMINI_API}/models/${geminiModel}:generateContent`, {
      method: "POST",
      headers: {"x-goog-api-key": key, "content-type": "application/json"},
      body: JSON.stringify(body),
    }).catch((error) => {
      if (attempt >= 6) throw error
      console.log(`gemini: ${error.cause?.code || error.message}, retrying in 30 s`)
    })

    if (!response) {
      await new Promise((resolve) => setTimeout(resolve, 30_000))
      continue
    }

    if (response.ok) {
      const parts = (await response.json()).candidates?.[0]?.content?.parts || []
      const audio = parts.find((part) => part.inlineData)
      if (audio) return Buffer.from(audio.inlineData.data, "base64")
      throw new Error("gemini returned no audio")
    }

    if (response.status === 429 && attempt < 6) {
      console.log("gemini: rate limited, waiting 30 s")
      await new Promise((resolve) => setTimeout(resolve, 30_000))
      continue
    }

    throw new Error(`gemini text-to-speech failed (${response.status}): ${(await response.text()).slice(0, 300)}`)
  }
}

// Some voices end (or start) a line with a short burst of noise after the
// speech. Cut sound shorter than a word off both edges, then fade the edges.
function cleanEdges(input, output) {
  const length = seconds(input)
  const detected = execFileSync("sh", ["-c", `ffmpeg -i '${input}' -af silencedetect=noise=-45dB:d=0.08 -f null - 2>&1`], {encoding: "utf8"})
  const silences = []
  for (const match of detected.matchAll(/silence_(start|end): ([\d.]+)/g)) {
    if (match[1] === "start") silences.push({start: Number(match[2]), end: length})
    else silences[silences.length - 1].end = Number(match[2])
  }

  let sounds = []
  let at = 0
  for (const silence of silences) {
    if (silence.start > at) sounds.push({start: at, end: silence.start})
    at = silence.end
  }
  if (at < length) sounds.push({start: at, end: length})

  const word = (sound) => sound.end - sound.start >= 0.26
  while (sounds.length > 1 && !word(sounds[0])) sounds.shift()
  while (sounds.length > 1 && !word(sounds[sounds.length - 1])) sounds.pop()

  const from = Math.max(0, sounds[0].start - 0.05)
  const to = Math.min(length, sounds[sounds.length - 1].end + 0.15)
  const fade = `afade=t=in:d=0.03,afade=t=out:st=${(to - from - 0.06).toFixed(3)}:d=0.06`
  execFileSync("ffmpeg", ["-y", "-loglevel", "error", "-ss", from.toFixed(3), "-t", (to - from).toFixed(3), "-i", input, "-af", fade, output])
  return output
}

// Captures every repaint at full (retina) resolution through Chrome's screencast,
// which is much sharper than Playwright's built-in video recording.
async function screencast(context, page) {
  const dir = path.join(OUT, "frames")
  fs.mkdirSync(dir, {recursive: true})
  const frames = []
  const cdp = await context.newCDPSession(page)
  cdp.on("Page.screencastFrame", ({data, metadata, sessionId}) => {
    const file = path.join(dir, `${String(frames.length).padStart(6, "0")}.jpg`)
    fs.writeFileSync(file, Buffer.from(data, "base64"))
    frames.push({file, at: metadata.timestamp * 1000})
    cdp.send("Page.screencastFrameAck", {sessionId}).catch(() => {})
  })
  await cdp.send("Page.startScreencast", {
    format: "jpeg",
    quality: 95,
    maxWidth: SIZE.width * 2,
    maxHeight: SIZE.height * 2,
  })
  return frames
}

// An ffmpeg concat list that shows each frame until the next one arrived.
function frameList(frames, start, end) {
  const shown = frames.filter((frame) => frame.at >= start)
  const before = frames.filter((frame) => frame.at < start).at(-1)
  if (before) shown.unshift({...before, at: start})
  const lines = shown.flatMap((frame, i) => {
    const next = i + 1 < shown.length ? shown[i + 1].at : end
    return [`file '${frame.file}'`, `duration ${((next - frame.at) / 1000).toFixed(4)}`]
  })
  lines.push(`file '${shown.at(-1).file}'`)
  const list = path.join(OUT, "frames.txt")
  fs.writeFileSync(list, lines.join("\n"))
  return list
}

function seconds(file) {
  return Number(
    execFileSync("ffprobe", ["-v", "error", "-show_entries", "format=duration", "-of", "csv=p=0", file])
      .toString()
      .trim(),
  )
}

function srtTime(s) {
  const ms = Math.round(s * 1000)
  const pad = (n, w = 2) => String(n).padStart(w, "0")
  return `${pad(Math.floor(ms / 3_600_000))}:${pad(Math.floor(ms / 60_000) % 60)}:${pad(Math.floor(ms / 1000) % 60)},${pad(ms % 1000, 3)}`
}

async function main() {
  if (!SAMPLE && !NARRATE) fs.rmSync(OUT, {recursive: true, force: true})
  fs.mkdirSync(OUT, {recursive: true})

  const lines = []
  for (const [i, scene] of scenes.slice(0, SAMPLE ? 3 : scenes.length).entries()) {
    const file = cleanEdges(await speak(scene.say), path.join(OUT, `line-${i}.wav`))
    lines.push({file, length: seconds(file)})
    console.log(`narration ${i + 1}: ${lines[i].length.toFixed(1)} s`)
  }

  if (NARRATE) {
    console.log(`all ${lines.length} lines are in ${VOICE_DIR}`)
    return
  }

  if (SAMPLE) {
    const list = path.join(OUT, "sample.txt")
    fs.writeFileSync(list, lines.map((line) => `file '${line.file}'`).join("\n"))
    const sample = path.join(OUT, `sample-${TTS}-${VOICE}.m4a`)
    execFileSync("ffmpeg", ["-y", "-loglevel", "error", "-f", "concat", "-safe", "0", "-i", list, "-c:a", "aac", sample])
    console.log(`sample: ${sample}`)
    return
  }

  const browser = await chromium.launch()
  const context = await browser.newContext({viewport: SIZE, deviceScaleFactor: 2})
  await context.addInitScript(CURSOR)
  const page = await context.newPage()
  const frames = await screencast(context, page)
  start = Date.now()
  const cues = []

  for (const [i, scene] of scenes.entries()) {
    if (scene.before) await scene.before(page)
    const at = (Date.now() - start) / 1000
    current = {at, length: lines[i].length, text: scene.say, label: scene.label}
    cues.push({at, ...lines[i], text: scene.say})
    console.log(`scene ${i + 1}/${scenes.length} at ${at.toFixed(1)}s`)
    if (page.url() !== "about:blank") await caption(page)
    await scene.run(page)
    const left = at + lines[i].length + (scene.hold ?? 0.7) - (Date.now() - start) / 1000
    if (left > 0) await page.waitForTimeout(left * 1000)
  }

  await page.waitForTimeout(1000)
  const end = Date.now()
  await context.close()
  await browser.close()
  const video = frameList(frames, start, end)

  const inputs = cues.flatMap((cue) => ["-i", cue.file])
  const delays = cues.map((cue, i) => `[${i + 1}:a]adelay=${Math.round((cue.at + VOICE_DELAY) * 1000)}:all=1[a${i}]`)
  const mix = `${cues.map((_, i) => `[a${i}]`).join("")}amix=inputs=${cues.length}:normalize=0[voice]`
  const mp4 = path.join(OUT, "pathfinder-demo.mp4")

  execFileSync("ffmpeg", [
    "-y", "-loglevel", "error", "-f", "concat", "-safe", "0", "-i", video, ...inputs,
    "-filter_complex", ["[0:v]fps=30,scale=2560:1600:flags=lanczos,format=yuv420p[video]", ...delays, mix].join(";"),
    "-map", "[video]", "-map", "[voice]",
    "-c:v", "libx264", "-preset", "slow", "-crf", "16", "-tune", "stillimage",
    "-c:a", "aac", "-b:a", "192k", "-movflags", "+faststart",
    mp4,
  ])

  const srt = cues
    .map((cue, i) => `${i + 1}\n${srtTime(cue.at + VOICE_DELAY)} --> ${srtTime(cue.at + VOICE_DELAY + cue.length)}\n${cue.text}\n`)
    .join("\n")
  fs.writeFileSync(path.join(OUT, "pathfinder-demo.srt"), srt)

  console.log(`done: ${mp4} (${seconds(mp4).toFixed(0)} s)`)
}

main().catch((error) => {
  console.error(error)
  process.exit(1)
})
