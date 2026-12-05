import cytoscape from "../../vendor/cytoscape"

const STRING = "#c62828"
const PAPER = "#f6efdc"

const style = [
  {
    selector: "node",
    style: {
      "shape": "round-rectangle",
      "width": 118,
      "height": 46,
      "background-color": PAPER,
      "border-width": 1,
      "border-color": "#d8cdb0",
      "label": "data(label)",
      "color": "#2b2622",
      "font-family": "ui-sans-serif, system-ui, sans-serif",
      "font-size": 13,
      "font-weight": 600,
      "text-valign": "center",
      "text-halign": "center",
      "text-wrap": "wrap",
      "text-max-width": 104,
      "underlay-color": "#000",
      "underlay-opacity": 0.18,
      "underlay-padding": 3,
      "underlay-shape": "round-rectangle",
      "transition-property": "background-color, border-color, opacity",
      "transition-duration": 400,
    },
  },
  {
    selector: "node[kind = 'you']",
    style: {
      "shape": "ellipse",
      "width": 64,
      "height": 64,
      "background-color": STRING,
      "border-color": "#7f1010",
      "border-width": 3,
      "color": "#fff",
    },
  },
  {
    selector: "node[kind = 'known']",
    style: {"background-color": "#cfd6dc", "border-color": "#a9b4bd", "color": "#4a545c"},
  },
  {selector: "node[?goal]", style: {"background-color": "#ffd54f", "border-color": "#e0a800"}},
  {
    selector: "node[status = 'done']",
    style: {"background-color": "#b8bec4", "border-color": "#8d969e", "color": "#3c4248", "opacity": 0.85},
  },
  {
    selector: "node[?next]",
    style: {"border-width": 4, "border-color": STRING, "underlay-color": STRING, "underlay-opacity": 0.35},
  },
  {selector: "node:selected", style: {"border-width": 4, "border-color": "#1565c0"}},
  {
    selector: "edge",
    style: {
      "curve-style": "unbundled-bezier",
      "control-point-distances": 18,
      "control-point-weights": 0.5,
      "width": 2.5,
      "line-color": STRING,
      "target-arrow-shape": "none",
      "opacity": 0.85,
      "transition-property": "line-color, width, opacity",
      "transition-duration": 400,
    },
  },
  {selector: "edge[kind = 'start']", style: {"line-color": "#4e342e", "width": 2, "line-style": "dotted", "opacity": 0.7}},
  {
    selector: "edge[kind = 'transfer']",
    style: {"line-color": "#1e88e5", "line-style": "dashed", "line-dash-pattern": [7, 5], "width": 2},
  },
  {selector: "edge[?next]", style: {"width": 5, "line-color": "#ff5252", "opacity": 1}},
]

const LAYOUT = {
  name: "breadthfirst",
  directed: true,
  roots: "#you",
  spacingFactor: 1.15,
  padding: 30,
  animate: true,
  animationDuration: 450,
  animationEasing: "ease-in-out-cubic",
}

export default {
  mounted() {
    this.cy = cytoscape({
      container: this.el,
      style,
      elements: [],
      minZoom: 0.3,
      maxZoom: 2.2,
      userZoomingEnabled: false,
      boxSelectionEnabled: false,
    })

    this.cy.on("tap", "node[kind = 'step']", (event) => {
      this.pushEvent("select_step", {skill_id: event.target.data("skill_id")})
    })

    this.handleEvent("map:reset", ({batches}) => this.reset(batches))
    this.handleEvent("map:reveal", ({batch}) => this.reveal(batch))
    this.handleEvent("map:remove", ({ids}) => this.remove(ids))
    this.handleEvent("map:sync", ({batches}) => this.sync(batches))

    this.pushEvent("map_ready", {})
  },

  destroyed() {
    clearTimeout(this.camera)
    this.cy && this.cy.destroy()
  },

  reset(batches) {
    this.cy.elements().remove()
    this.cy.add(toElements(batches))
    this.layout({animate: false})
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
    this.layout()
    clearTimeout(this.camera)
    this.camera = setTimeout(() => {
      this.cy.animate({center: {eles: added}, zoom: 0.9}, {duration: 350})
    }, LAYOUT.animationDuration)
  },

  remove(ids) {
    const gone = this.cy.collection(ids.map((id) => this.cy.getElementById(id)))
    gone.animate({style: {opacity: 0}}, {duration: 400, complete: () => gone.remove()})
  },

  sync(batches) {
    this.cy.resize()
    const wanted = toElements(batches)
    const ids = new Set(wanted.map((element) => element.data.id))

    this.cy.elements().filter((element) => !ids.has(element.id())).remove()

    for (const element of wanted) {
      const existing = this.cy.getElementById(element.data.id)
      existing.empty() ? this.cy.add(element) : existing.data(element.data)
    }

    this.layout()
    clearTimeout(this.camera)
    this.camera = setTimeout(() => {
      this.cy.stop(true)
      this.frame(true)
    }, LAYOUT.animationDuration + 50)
  },

  // Fit the whole board, but never magnify a small path past a readable size.
  frame(animate) {
    const box = this.cy.elements().boundingBox()
    if (!box.w || !box.h) return
    const padding = 40
    const zoom = Math.min(1, (this.cy.width() - padding * 2) / box.w, (this.cy.height() - padding * 2) / box.h)
    const pan = {
      x: (this.cy.width() - zoom * (box.x1 + box.x2)) / 2,
      y: (this.cy.height() - zoom * (box.y1 + box.y2)) / 2,
    }
    animate ? this.cy.animate({zoom, pan}, {duration: 600}) : this.cy.viewport({zoom, pan})
  },

  layout(options = {}) {
    if (this.running) this.running.stop()
    this.running = this.cy.layout({...LAYOUT, ...options})
    this.running.run()
  },
}

function fadeIn(elements) {
  elements.style("opacity", 0)
  elements.animate(
    {style: {opacity: 1}},
    {duration: 450, complete: () => elements.removeStyle("opacity")},
  )
}

function toElements(batches) {
  return batches.flatMap(({node, edges}) => [
    {group: "nodes", data: node},
    ...edges.map((edge) => ({group: "edges", data: edge})),
  ])
}
