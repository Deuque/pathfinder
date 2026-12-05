// Records the Pathfinder demo video with no human in the loop: Playwright
// drives the app, macOS `say` reads the narration, ffmpeg joins them.
//
//   APP_URL     the app with a working model (default http://localhost:4000)
//   RULES_URL   the same app started with LLM_MODE=fail (default http://localhost:4001)
//   VOICE       a macOS voice (default Samantha)
//
// Output: demo/out/pathfinder-demo.mp4 and pathfinder-demo.srt (captions).

import {chromium} from "playwright"
import {execFileSync} from "node:child_process"
import fs from "node:fs"
import path from "node:path"

const APP = process.env.APP_URL || "http://localhost:4000"
const RULES = process.env.RULES_URL || "http://localhost:4001"
const VOICE = process.env.VOICE || "Samantha"
const OUT = path.join(path.dirname(new URL(import.meta.url).pathname), "out")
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
    say: "This is Pathfinder. Tell it what you can do and where you want to go, and it maps the way there, one twenty-minute task a day.",
    run: async (page) => {
      await page.goto(APP)
      await page.waitForTimeout(2500)
      await type(page, page.locator("#profile-form input"), "Alex")
      await click(page, page.locator("#create-profile"))
      await page.waitForSelector("#setup-skills")
      profileUrl = page.url()
    },
  },
  {
    say: "First, the skill profile. Instead of searching a hundred skills, Alex pastes a CV, or a GitHub link. The AI suggests skills, each with a level and the evidence it found.",
    run: async (page) => {
      await hover(page, page.locator("#import-tab-github"))
      await click(page, page.locator("#import-tab-cv"))
      await page.locator("#cv-text").fill(CV)
      await page.waitForTimeout(600)
      await click(page, page.locator("#cv-import"))
      await page.waitForSelector("#import-review", {timeout: 60_000})
      await page.locator("#import-review").scrollIntoViewIfNeeded()
    },
  },
  {
    say: "Every suggestion is checked against the fixed skill graph, so the AI can't invent skills. Alex adjusts a level, then adds them.",
    run: async (page) => {
      const levels = page.locator("#import-review select")
      await hover(page, levels.last())
      await levels.last().selectOption("2")
      await page.waitForTimeout(500)
      await click(page, page.locator("#import-add"))
      await page.waitForSelector("#known-skills li[id^='skill-']")
      await page.locator("#known-skills").scrollIntoViewIfNeeded()
    },
  },
  {
    say: "Next, the goal, in plain words. The AI turns it into target skills, again only from the graph.",
    run: async (page) => {
      await click(page, page.locator("#setup-next"))
      await type(page, page.locator("#goal-text"), "Backend developer at a fintech, building Java and Spring Boot services")
      await click(page, page.locator("#interpret-goal"))
      await page.waitForSelector("#interpretation", {timeout: 60_000})
      await page.locator("#interpretation").scrollIntoViewIfNeeded()
    },
  },
  {
    say: "Gap analysis shows only what's missing, plus the prerequisites those skills need. What Alex already knows is covered, and anything unwanted can be skipped.",
    run: async (page) => {
      await click(page, page.locator("#save-goal"))
      await page.waitForSelector("#gap-missing")
      await page.locator("#gap-missing").scrollIntoViewIfNeeded()
      await page.waitForTimeout(1500)
      await page.mouse.wheel(0, 300)
    },
  },
  {
    say: "The learning path is drawn as a route: numbered stops in prerequisite order, from Alex to the goal.",
    run: async (page) => {
      await click(page, page.locator("#plan-path"))
      await page.waitForSelector("#dashboard")
      await page.locator("#skill-map").scrollIntoViewIfNeeded()
      await page.waitForTimeout(5000)
    },
  },
  {
    say: "Each step is split into twenty-minute sessions, each with a concrete task and a self-check, written by the AI coach.",
    run: async (page) => {
      await page.evaluate(() => window.scrollTo({top: 0, behavior: "smooth"}))
      await click(page, page.locator("#plan-sessions"))
      await page.waitForSelector("#next-session", {timeout: 60_000})
      await page.waitForTimeout(1500)
    },
  },
  {
    say: "Progress: Alex does today's session and checks it off. Finishing a whole step turns its stop green, and the map moves on to the next one.",
    run: async (page) => {
      await click(page, page.locator("#complete-today"))
      await page.waitForTimeout(1800)
      await click(page, page.locator("#open-today-step"))
      await page.waitForSelector("#complete-step")
      await click(page, page.locator("#complete-step"))
      await page.waitForTimeout(1200)
      await click(page, page.locator("#close-step"))
      await page.locator("#skill-map").scrollIntoViewIfNeeded()
      await page.waitForTimeout(2500)
    },
  },
  {
    say: "Miss a few days, and nothing goes overdue. The plan slides forward, opens with a short recap, and eases you back in with a shorter session.",
    run: async (page) => {
      const later = new Date(Date.now() + 4 * 86_400_000).toISOString().slice(0, 10)
      await page.goto(`${profileUrl}?today=${later}`)
      await page.waitForSelector("#recap")
      await hover(page, page.locator("#recap"))
      await page.waitForTimeout(2500)
    },
  },
  {
    say: "Disagree with the order? Move a step. If that breaks a prerequisite, the coach pushes back and explains why.",
    run: async (page) => {
      await page.locator("#skill-map").scrollIntoViewIfNeeded()
      await click(page, page.locator("#reorder-from-map"))
      await page.waitForSelector("#steps")
      await click(page, await stepToMoveUp(page))
      await page.waitForSelector("#debate p", {timeout: 60_000})
      await page.locator("#debate").scrollIntoViewIfNeeded()
      await page.waitForTimeout(2500)
    },
  },
  {
    say: "Now the failure case. This is the same app, started with every AI call forced to fail. Ask for suggestions, and simple rules answer instead. The screen says so, and nothing breaks.",
    run: async (page) => {
      await page.goto(profileUrl.replace(APP, RULES))
      await page.waitForSelector("#dashboard")
      await click(page, page.locator("#open-editor"))
      await page.waitForTimeout(600)
      const goal = page.locator("#goal-text")
      await goal.scrollIntoViewIfNeeded()
      await goal.fill("")
      await type(page, goal, "Frontend developer")
      await click(page, page.locator("#interpret-goal"))
      await page.waitForSelector("#interpretation-source")
      await page.locator("#interpretation").scrollIntoViewIfNeeded()
      await hover(page, page.locator("#interpretation-source"))
    },
  },
  {
    say: "Timeouts, invalid answers and outages all end up here, after one retry. After repeated failures a circuit breaker pauses the AI for a minute.",
    run: async (page) => {
      await page.waitForTimeout(2000)
      await click(page, page.locator("#close-editor"))
    },
  },
  {
    say: "That's Pathfinder: Elixir, Phoenix LiveView, and an AI coach that can't make things up. Thanks for watching.",
    run: async (page) => {
      await page.goto(profileUrl)
      await page.waitForSelector("#dashboard")
      await page.waitForTimeout(1500)
    },
  },
]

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
  if (box) await page.mouse.move(box.x + box.width / 2, box.y + box.height / 2, {steps: 25})
  await page.waitForTimeout(250)
}

async function click(page, locator) {
  await hover(page, locator)
  await locator.click()
  await page.waitForTimeout(400)
}

async function type(page, locator, text) {
  await click(page, locator)
  await locator.pressSequentially(text, {delay: 45})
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
  fs.rmSync(OUT, {recursive: true, force: true})
  fs.mkdirSync(OUT, {recursive: true})

  const lines = scenes.map((scene, i) => {
    const file = path.join(OUT, `line-${i}.aiff`)
    execFileSync("say", ["-v", VOICE, "-r", "178", "-o", file, scene.say])
    return {file, length: seconds(file)}
  })

  const browser = await chromium.launch()
  const context = await browser.newContext({viewport: SIZE, recordVideo: {dir: OUT, size: SIZE}})
  await context.addInitScript(CURSOR)
  const page = await context.newPage()
  const start = Date.now()
  const cues = []

  for (const [i, scene] of scenes.entries()) {
    const at = (Date.now() - start) / 1000
    cues.push({at, ...lines[i], text: scene.say})
    console.log(`scene ${i + 1}/${scenes.length} at ${at.toFixed(1)}s`)
    await scene.run(page)
    const left = at + lines[i].length + 0.6 - (Date.now() - start) / 1000
    if (left > 0) await page.waitForTimeout(left * 1000)
  }

  await page.waitForTimeout(1000)
  const video = await page.video().path()
  await context.close()
  await browser.close()

  const inputs = cues.flatMap((cue) => ["-i", cue.file])
  const delays = cues.map((cue, i) => `[${i + 1}:a]adelay=${Math.round(cue.at * 1000)}:all=1[a${i}]`)
  const mix = `${cues.map((_, i) => `[a${i}]`).join("")}amix=inputs=${cues.length}:normalize=0[voice]`
  const mp4 = path.join(OUT, "pathfinder-demo.mp4")

  execFileSync("ffmpeg", [
    "-y", "-loglevel", "error", "-i", video, ...inputs,
    "-filter_complex", [...delays, mix].join(";"),
    "-map", "0:v", "-map", "[voice]",
    "-c:v", "libx264", "-pix_fmt", "yuv420p", "-crf", "20", "-c:a", "aac", "-b:a", "160k",
    mp4,
  ])

  const srt = cues
    .map((cue, i) => `${i + 1}\n${srtTime(cue.at)} --> ${srtTime(cue.at + cue.length)}\n${cue.text}\n`)
    .join("\n")
  fs.writeFileSync(path.join(OUT, "pathfinder-demo.srt"), srt)

  console.log(`done: ${mp4} (${seconds(mp4).toFixed(0)} s)`)
}

main().catch((error) => {
  console.error(error)
  process.exit(1)
})
