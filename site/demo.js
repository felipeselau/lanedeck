const demo = document.querySelector(".demo");
const button = demo.querySelector(".tidy");
const status = demo.querySelector("[role=status]");
const words = button.dataset;
let cleaned = false;

button.hidden = false;
button.addEventListener("click", () => {
  cleaned = !cleaned;
  demo.classList.toggle("cleaned", cleaned);
  button.textContent = cleaned ? words.restore : words.clean;
  status.textContent = cleaned ? words.after : words.before;
});
