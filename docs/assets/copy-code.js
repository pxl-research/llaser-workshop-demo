// Adds a "Copy" button to every code block on the page, so a long text such as
// the hardened system prompt can be copied with one click.

const COPY_LABEL = "Copy";
const DONE_LABEL = "Copied";
const FAILED_LABEL = "Select and copy by hand";
const LABEL_RESET_MS = 2000;

async function copyBlockText(block, button) {
  try {
    await navigator.clipboard.writeText(block.innerText);
    button.textContent = DONE_LABEL;
  } catch {
    // The clipboard needs https or localhost; on other pages, copying by hand still works.
    button.textContent = FAILED_LABEL;
  }
  setTimeout(() => {
    button.textContent = COPY_LABEL;
  }, LABEL_RESET_MS);
}

function addCopyButton(block) {
  const button = document.createElement("button");
  button.type = "button";
  button.className = "copy-button";
  button.textContent = COPY_LABEL;
  button.addEventListener("click", () => copyBlockText(block, button));
  block.parentElement.classList.add("has-copy-button");
  block.before(button);
}

for (const block of document.querySelectorAll("main pre")) {
  addCopyButton(block);
}
