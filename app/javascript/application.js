// Configure your import map in config/importmap.rb. Read more: https://github.com/rails/importmap-rails
import "@hotwired/turbo-rails"
import "controllers"

// Register service worker for PWA support
if ("serviceWorker" in navigator) {
  navigator.serviceWorker.register("/service-worker.js")
}

// Action Cable hands broadcasts to several threads, so an older one can arrive last. Compared
// when drawing, because Turbo announces a second one before it has drawn the first.
document.addEventListener("turbo:before-stream-render", ({ detail }) => {
  const draw = detail.render
  detail.render = (stream) => {
    keepNewest(stream.templateElement?.content)
    return draw(stream)
  }
})

function keepNewest(arriving) {
  arriving?.querySelectorAll("[id][data-rendered-at]").forEach((element) => {
    const shown = document.getElementById(element.id)
    if (Number(shown?.dataset.renderedAt) > Number(element.dataset.renderedAt)) element.replaceWith(shown.cloneNode(true))
  })
}
