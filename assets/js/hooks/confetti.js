// A small canvas confetti burst, fired by the server with push_event("confetti", %{size: ...}).
const COLORS = ["#6366f1", "#ec4899", "#f59e0b", "#10b981", "#ef4444", "#ffd54f"]
const COUNTS = {small: 40, big: 120, huge: 260}

export default {
  mounted() {
    this.ctx = this.el.getContext("2d")
    this.pieces = []
    this.resize = () => {
      this.el.width = window.innerWidth * devicePixelRatio
      this.el.height = window.innerHeight * devicePixelRatio
    }
    this.resize()
    window.addEventListener("resize", this.resize)
    this.handleEvent("confetti", ({size}) => this.burst(COUNTS[size] || COUNTS.small))
  },

  destroyed() {
    window.removeEventListener("resize", this.resize)
    cancelAnimationFrame(this.frame)
  },

  burst(count) {
    if (matchMedia("(prefers-reduced-motion: reduce)").matches) return
    const {width, height} = this.el
    for (let i = 0; i < count; i++) {
      const angle = -Math.PI / 2 + (Math.random() - 0.5) * 1.6
      const speed = (8 + Math.random() * 12) * devicePixelRatio
      this.pieces.push({
        x: width / 2 + (Math.random() - 0.5) * width * 0.3,
        y: height * 0.75,
        vx: Math.cos(angle) * speed,
        vy: Math.sin(angle) * speed,
        size: (5 + Math.random() * 6) * devicePixelRatio,
        spin: Math.random() * Math.PI,
        vspin: (Math.random() - 0.5) * 0.4,
        color: COLORS[i % COLORS.length],
        life: 0,
      })
    }
    if (!this.frame) this.tick()
  },

  tick() {
    const {ctx, el} = this
    ctx.clearRect(0, 0, el.width, el.height)
    this.pieces = this.pieces.filter(p => p.life < 180 && p.y < el.height + 40)
    for (const p of this.pieces) {
      p.life++
      p.vy += 0.35 * devicePixelRatio
      p.vx *= 0.985
      p.x += p.vx
      p.y += p.vy
      p.spin += p.vspin
      ctx.save()
      ctx.globalAlpha = Math.max(0, 1 - p.life / 180)
      ctx.translate(p.x, p.y)
      ctx.rotate(p.spin)
      ctx.fillStyle = p.color
      ctx.fillRect(-p.size / 2, -p.size / 4, p.size, p.size / 2)
      ctx.restore()
    }
    this.frame = this.pieces.length ? requestAnimationFrame(() => this.tick()) : null
  },
}
