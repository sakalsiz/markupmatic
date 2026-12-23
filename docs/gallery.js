// The thumbnails are direct links to the PNGs when JavaScript is unavailable.
const slides = Array.from(document.querySelectorAll(".strip a"));
const stage = document.querySelector("#stage");
const preview = stage.querySelector("img");
const description = document.querySelector("#description");
const viewer = document.querySelector("#viewer");
const full = document.querySelector("#full");
const original = document.querySelector("#original");
const position = document.querySelector("#position");
let current = 0;

function showFullImage() {
  original.href = stage.href;
  full.alt = preview.alt;
  full.src = stage.href;
  position.textContent = (current + 1) + " / " + slides.length;
}

function selectSlide(index) {
  slides[current].removeAttribute("aria-current");
  current = (index + slides.length) % slides.length;
  const slide = slides[current];
  const thumbnail = slide.querySelector("img");
  slide.setAttribute("aria-current", "true");
  stage.href = slide.href;
  preview.src = thumbnail.src;
  preview.alt = thumbnail.alt;
  description.textContent = thumbnail.alt;
  if (viewer.open) showFullImage();
}

function plainClick(event) {
  return !event.metaKey && !event.ctrlKey && !event.shiftKey && !event.altKey && event.button === 0;
}

slides.forEach((slide, index) => {
  slide.addEventListener("click", event => {
    if (!plainClick(event)) return;
    event.preventDefault();
    selectSlide(index);
  });
});

function navigate(event) {
  if (event.altKey || event.ctrlKey || event.metaKey || event.shiftKey) return;
  if (event.key !== "ArrowLeft" && event.key !== "ArrowRight") return;
  event.preventDefault();
  selectSlide(current + (event.key === "ArrowLeft" ? -1 : 1));
  if (!viewer.open && event.target !== stage) slides[current].focus();
}

document.querySelector(".gallery").addEventListener("keydown", navigate);
viewer.addEventListener("keydown", navigate);

stage.addEventListener("click", event => {
  if (!plainClick(event) || !viewer.showModal) return;
  event.preventDefault();
  showFullImage();
  viewer.showModal();
});

document.querySelector("#previous").addEventListener("click", () => selectSlide(current - 1));
document.querySelector("#next").addEventListener("click", () => selectSlide(current + 1));
document.querySelector("#close").addEventListener("click", () => viewer.close());
viewer.addEventListener("click", event => {
  if (event.target === viewer) viewer.close();
});
