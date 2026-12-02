const message = document.getElementById("copy-message");

for (const button of document.querySelectorAll("[data-copy]")) {
    if (!navigator.clipboard) {
        continue;
    }

    button.hidden = false;
    let reset;
    button.addEventListener("click", async () => {
        const code = document.getElementById(button.dataset.copy);
        clearTimeout(reset);

        try {
            await navigator.clipboard.writeText(code.textContent);
            button.textContent = "Copied";
            button.dataset.copied = "true";
            message.textContent = "Copied to clipboard.";
        } catch {
            button.textContent = "Select text";
            const selection = window.getSelection();
            const range = document.createRange();
            range.selectNodeContents(code);
            selection.removeAllRanges();
            selection.addRange(range);
            message.textContent = "Code selected. Use your keyboard to copy it.";
        }

        reset = setTimeout(() => {
            button.textContent = "Copy";
            delete button.dataset.copied;
            message.textContent = "";
        }, 2200);
    });
}
