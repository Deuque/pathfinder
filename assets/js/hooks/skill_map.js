import cytoscape from "../../vendor/cytoscape"

const COL = 170
const ROW = 210
const INDIGO = "#6366f1"
const PINK = "#ec4899"
const EMERALD = "#10b981"
const AMBER = "#fbbf24"
const INK = "#e0e7ff"

const style = [
  {
    selector: "node",
    style: {
      "label": "data(label)",
      "color": INK,
      "font-family": "ui-sans-serif, system-ui, sans-serif",
      "font-size": 13,
      "font-weight": 600,
      "text-wrap": "wrap",
      "text-max-width": 130,
      "transition-property": "background-color, border-color, opacity",
      "transition-duration": 400,
    },
  },
  {
    selector: "node[kind = 'step']",
    style: {
      "label": "data(name)",
      "shape": "ellipse",
      "width": 54,
      "height": 54,
      "background-color": "#f8fafc",
      "background-image": "data(icon)",
      "background-fit": "contain",
      "border-width": 3,
      "border-color": "#a5b4fc",
      "text-valign": "bottom",
      "text-margin-y": 10,
      "underlay-color": INDIGO,
      "underlay-opacity": 0.25,
      "underlay-padding": 5,
      "underlay-shape": "ellipse",
    },
  },
  {selector: "node[kind = 'step'][?goal]", style: {"border-color": AMBER, "border-width": 4}},
  {
    selector: "node[status = 'done']",
    style: {"background-color": EMERALD, "border-color": "#6ee7b7", "color": "#a7f3d0", "underlay-opacity": 0},
  },
  {
    selector: "node[?next]",
    style: {
      "background-color": PINK,
      "border-color": "#fbcfe8",
      "underlay-color": PINK,
      "underlay-opacity": 0.4,
      "underlay-padding": 8,
      "color": "#fff",
      "font-size": 14,
    },
  },
  {selector: "node[kind = 'step']:selected", style: {"border-color": "#fff", "border-width": 5}},
  {
    selector: "node[kind = 'you']",
    style: {
      "shape": "ellipse",
      "width": 66,
      "height": 66,
      "background-fill": "linear-gradient",
      "background-gradient-stop-colors": `${INDIGO} ${PINK}`,
      "background-gradient-direction": "to-bottom-right",
      "border-width": 3,
      "border-color": "#fff",
      "text-valign": "center",
      "color": "#fff",
      "font-size": 15,
      "font-weight": 800,
      "underlay-color": PINK,
      "underlay-opacity": 0.3,
      "underlay-padding": 8,
      "underlay-shape": "ellipse",
    },
  },
  {
    selector: "node[kind = 'finish']",
    style: {
      "shape": "round-rectangle",
      "width": 104,
      "height": 40,
      "background-color": AMBER,
      "border-width": 0,
      "text-valign": "center",
      "color": "#422006",
      "font-size": 14,
      "font-weight": 800,
      "underlay-color": AMBER,
      "underlay-opacity": 0.3,
      "underlay-padding": 6,
      "underlay-shape": "round-rectangle",
    },
  },
  {
    selector: "node[kind = 'known']",
    style: {
      "shape": "round-rectangle",
      "width": (node) => node.data("label").length * 6.6 + 24,
      "height": 26,
      "background-color": "#334155",
      "background-opacity": 0.9,
      "border-width": 1,
      "border-color": "#64748b",
      "text-valign": "center",
      "color": "#cbd5e1",
      "font-size": 11,
      "font-weight": 600,
    },
  },
  {
    selector: "edge",
    style: {
      "curve-style": "unbundled-bezier",
      "control-point-distances": 30,
      "width": 1.5,
      "line-color": "#94a3b8",
      "opacity": 0.35,
      "target-arrow-shape": "none",
      "transition-property": "opacity, width",
      "transition-duration": 250,
    },
  },
  {selector: "edge[kind = 'start']", style: {"display": "none"}},
  {selector: "edge.between-stops", style: {"opacity": 0}},
  {
    selector: "edge[kind = 'transfer']",
    style: {"line-style": "dashed", "line-dash-pattern": [5, 5], "line-color": "#60a5fa", "opacity": 0.6},
  },
  {selector: "edge.focus", style: {"opacity": 0.95, "width": 2.5}},
  {
    selector: "edge[kind = 'road']",
    style: {
      "curve-style": "unbundled-bezier",
      "control-point-distances": "data(bend)",
      "control-point-weights": 0.5,
      "width": 7,
      "line-cap": "round",
      "line-color": "#ffffff",
      "opacity": 0.18,
      "line-style": "dashed",
      "line-dash-pattern": [1, 13],
      "z-index": 0,
    },
  },
  {
    selector: "edge[kind = 'road'][state = 'done']",
    style: {
      "line-style": "solid",
      "opacity": 1,
      "line-fill": "linear-gradient",
      "line-gradient-stop-colors": `${EMERALD} ${INDIGO}`,
    },
  },
  {
    selector: "edge[kind = 'road'][state = 'next']",
    style: {
      "opacity": 1,
      "width": 6,
      "line-color": PINK,
      "line-dash-pattern": [12, 10],
    },
  },
]

export default {
  mounted() {
    this.cy = cytoscape({
      container: this.el,
      style,
      elements: [],
      minZoom: 0.3,
      maxZoom: 2,
      userZoomingEnabled: false,
      boxSelectionEnabled: false,
      autoungrabify: true,
    })

    this.cy.on("tap", "node[kind = 'step']", (event) => {
      this.pushEvent("select_step", {skill_id: event.target.data("skill_id")})
    })

    this.cy.on("mouseover", "node[kind = 'step'], node[kind = 'known']", (event) => {
      event.target.connectedEdges("[kind = 'prereq'], [kind = 'transfer']").addClass("focus")
      this.el.style.cursor = event.target.data("kind") === "step" ? "pointer" : "default"
    })

    this.cy.on("mouseout", "node", (event) => {
      event.target.connectedEdges().removeClass("focus")
      this.el.style.cursor = "default"
    })

    this.handleEvent("map:reset", ({batches}) => this.reset(batches))
    this.handleEvent("map:reveal", ({batch}) => this.reveal(batch))
    this.handleEvent("map:remove", ({ids}) => this.remove(ids))
    this.handleEvent("map:sync", ({batches}) => this.sync(batches))

    this.animate()
    this.pushEvent("map_ready", {})
  },

  destroyed() {
    clearTimeout(this.camera)
    cancelAnimationFrame(this.frameRequest)
    this.cy && this.cy.destroy()
  },

  reset(batches) {
    this.cy.elements().remove()
    this.cy.add(toElements(batches))
    this.arrange(false)
    this.frame(false)
  },

  reveal({node, edges}) {
    const added = this.cy.add([{group: "nodes", data: node}])
    const links = this.cy.add(
      edges
        .filter((edge) => this.cy.getElementById(edge.id).empty())
        .map((edge) => ({group: "edges", data: edge})),
    )

    fadeIn(added.union(links))
    this.arrange(true, added)
    clearTimeout(this.camera)
    this.camera = setTimeout(() => {
      this.cy.animate({center: {eles: added}, zoom: 1}, {duration: 350})
    }, 300)
  },

  remove(ids) {
    const gone = this.cy.collection(ids.map((id) => this.cy.getElementById(id)))
    gone.animate({style: {opacity: 0}}, {duration: 400, complete: () => gone.remove()})
  },

  sync(batches) {
    this.cy.resize()
    const wanted = toElements(batches)
    const ids = new Set(wanted.map((element) => element.data.id))

    this.cy
      .elements()
      .filter((element) => !ids.has(element.id()) && !isOwn(element))
      .remove()

    let fresh = this.cy.collection()
    for (const element of wanted) {
      const existing = this.cy.getElementById(element.data.id)
      if (existing.empty()) {
        const added = this.cy.add(element)
        fadeIn(added)
        fresh = fresh.union(added)
      } else {
        existing.data(element.data)
      }
    }

    this.arrange(true, fresh)
    clearTimeout(this.camera)
    this.camera = setTimeout(() => {
      this.cy.stop(true)
      this.frame(true)
    }, 450)
  },

  // Lay the steps out as a winding road from "you" to the goal flag, with the
  // skills you already know sitting above the first step they help with.
  arrange(animate, instant = this.cy.collection()) {
    const cy = this.cy
    const stops = cy.nodes("[kind = 'step']").sort((a, b) => a.data("position") - b.data("position"))
    const you = cy.getElementById("you")

    let finish = cy.getElementById("finish")
    if (stops.empty()) {
      finish.remove()
    } else if (finish.empty()) {
      finish = cy.add({group: "nodes", data: {id: "finish", kind: "finish", label: "🏁 Goal"}})
      fadeIn(finish)
    }
    instant = instant.union(finish)

    const route = [you, ...stops.toArray(), finish].filter((node) => node.nonempty())
    const perRow = Math.max(3, Math.min(6, Math.floor((cy.width() - 80) / COL)))
    const positions = {}

    route.forEach((node, i) => {
      const row = Math.floor(i / perRow)
      const col = row % 2 ? perRow - 1 - (i % perRow) : i % perRow
      positions[node.id()] = {x: col * COL, y: row * ROW}
    })

    this.placeKnown(stops, positions)
    this.buildRoad(route)
    instant.nodes().forEach((node) => positions[node.id()] && node.position(positions[node.id()]))

    stops.forEach((node) => node.data("icon", stopIcon(node)))
    cy.edges("[kind = 'prereq']").forEach((edge) => {
      edge.toggleClass("between-stops", edge.source().data("kind") === "step")
    })
    cy.elements().removeStyle("underlay-padding line-dash-offset")

    cy.elements().not(instant).layout({
      name: "preset",
      positions: (node) => positions[node.id()] || {x: 0, y: 0},
      fit: false,
      animate,
      animationDuration: 450,
      animationEasing: "ease-in-out-cubic",
    }).run()
  },

  placeKnown(stops, positions) {
    const byAnchor = new Map()

    this.cy.nodes("[kind = 'known']").forEach((known) => {
      const anchor = known
        .connectedEdges("[kind = 'prereq'], [kind = 'transfer']")
        .connectedNodes("[kind = 'step']")
        .min((step) => step.data("position")).ele

      const key = anchor ? anchor.id() : "you"
      byAnchor.set(key, [...(byAnchor.get(key) || []), known])
    })

    for (const [anchorId, chips] of byAnchor) {
      const base = positions[anchorId] || {x: 0, y: 0}
      chips.forEach((chip, j) => {
        positions[chip.id()] = {x: base.x + (j - (chips.length - 1) / 2) * 110, y: base.y - 82}
      })
    }
  },

  buildRoad(route) {
    const segments = route.slice(1).map((node, i) => {
      const from = route[i]
      const state =
        node.data("status") === "done" || (node.data("kind") === "finish" && allDone(route))
          ? "done"
          : node.data("next")
            ? "next"
            : "todo"
      const bend = i % 2 === 0 ? 34 : -34
      return {id: `road:${from.id()}->${node.id()}`, source: from.id(), target: node.id(), kind: "road", state, bend}
    })

    const wanted = new Set(segments.map((segment) => segment.id))
    this.cy.edges("[kind = 'road']").filter((edge) => !wanted.has(edge.id())).remove()

    for (const segment of segments) {
      const existing = this.cy.getElementById(segment.id)
      existing.empty() ? fadeIn(this.cy.add({group: "edges", data: segment})) : existing.data(segment)
    }
  },

  // Fit the whole board, but never magnify a small path past a readable size.
  frame(animate) {
    const box = this.cy.elements().boundingBox()
    if (!box.w || !box.h) return
    const padding = 48
    const zoom = Math.min(1, (this.cy.width() - padding * 2) / box.w, (this.cy.height() - padding * 2) / box.h)
    const pan = {
      x: (this.cy.width() - zoom * (box.x1 + box.x2)) / 2,
      y: (this.cy.height() - zoom * (box.y1 + box.y2)) / 2,
    }
    animate ? this.cy.animate({zoom, pan}, {duration: 600}) : this.cy.viewport({zoom, pan})
  },

  // The next stop breathes and its road segment flows towards it.
  animate() {
    if (window.matchMedia("(prefers-reduced-motion: reduce)").matches) return

    const tick = (time) => {
      this.cy.batch(() => {
        this.cy.nodes("[?next]").style("underlay-padding", 9 + 5 * Math.sin(time / 380))
        this.cy.edges("[state = 'next']").style("line-dash-offset", -(time / 40) % 22)
      })
      this.frameRequest = requestAnimationFrame(tick)
    }

    this.frameRequest = requestAnimationFrame(tick)
  },
}

function isOwn(element) {
  return element.id() === "finish" || element.data("kind") === "road"
}

function allDone(route) {
  return route.every((node) => node.data("kind") !== "step" || node.data("status") === "done")
}

function stopIcon(node) {
  const done = node.data("status") === "done"
  const next = node.data("next")
  const text = done ? "✓" : String(node.data("position"))
  const color = done || next ? "#ffffff" : "#4338ca"
  const svg =
    `<svg xmlns="http://www.w3.org/2000/svg" width="54" height="54">` +
    `<text x="27" y="28" text-anchor="middle" dominant-baseline="central" ` +
    `font-family="ui-sans-serif, system-ui, sans-serif" font-size="${done ? 26 : 22}" ` +
    `font-weight="800" fill="${color}">${text}</text></svg>`
  return `data:image/svg+xml;utf8,${encodeURIComponent(svg)}`
}

function fadeIn(elements) {
  elements.forEach((element) => {
    const target = Number(element.style("opacity"))
    element.style("opacity", 0)
    element.animate(
      {style: {opacity: target}},
      {duration: 450, complete: () => element.removeStyle("opacity")},
    )
  })
}

function toElements(batches) {
  return batches.flatMap(({node, edges}) => [
    {group: "nodes", data: node},
    ...edges.map((edge) => ({group: "edges", data: edge})),
  ])
}
