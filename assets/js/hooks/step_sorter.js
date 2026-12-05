import Sortable from "../../vendor/sortable"

export default {
  mounted() {
    this.sortable = Sortable.create(this.el, {
      animation: 160,
      handle: "[data-drag-handle]",
      ghostClass: "opacity-40",
      forceFallback: true,
      fallbackClass: "step-dragging",
      onEnd: ({item, oldIndex, newIndex}) => {
        if (oldIndex === newIndex) return
        this.pushEvent("reorder", {step_id: Number(item.dataset.stepId), to: newIndex + 1})
      },
    })
  },

  destroyed() {
    this.sortable && this.sortable.destroy()
  },
}
