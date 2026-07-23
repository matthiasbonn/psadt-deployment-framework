let currentSummary = null;

const output = document.querySelector("#output");

function writeOutput(value) {
  output.textContent = typeof value === "string" ? value : JSON.stringify(value, null, 2);
}

async function api(path, options = {}) {
  const response = await fetch(path, {
    headers: { "Content-Type": "application/json" },
    ...options
  });
  const body = await response.json();
  if (!response.ok || body.success === false) {
    throw new Error(body.error || `HTTP ${response.status}`);
  }
  return body;
}

function packageOptions() {
  return currentSummary.catalog.packages
    .map((pkg) => `<option value="${pkg.id}">${pkg.displayName || pkg.id}</option>`)
    .join("");
}

function renderClients(states) {
  const body = document.querySelector("#clientsBody");
  body.innerHTML = states.map((state) => {
    const freeMb = state.inventory && state.inventory.systemDriveFreeMb ? state.inventory.systemDriveFreeMb : "";
    return `
      <tr>
        <td>${state.clientId || ""}</td>
        <td>${state.ring || ""}</td>
        <td>${state.lastRun || ""}</td>
        <td class="ok">${state.ok}</td>
        <td class="warn">${state.deferred}</td>
        <td class="bad">${state.failed}</td>
        <td>${state.pendingReboot ? "ja" : "nein"}</td>
        <td>${freeMb}</td>
      </tr>`;
  }).join("");
}

function renderPackages(packages) {
  const body = document.querySelector("#packagesBody");
  body.innerHTML = packages.map((pkg) => {
    const blocked = Array.isArray(pkg.blockedVersions) ? pkg.blockedVersions.join(", ") : "";
    return `
      <tr>
        <td>${pkg.displayName || pkg.id}</td>
        <td>${pkg.rings?.dev || ""}</td>
        <td>${pkg.rings?.pilot || ""}</td>
        <td>${pkg.rings?.broad || ""}</td>
        <td>${blocked}</td>
        <td>${pkg.rollbackVersion || ""}</td>
        <td><button class="secondary" type="button" data-package="${pkg.id}">Details</button></td>
      </tr>`;
  }).join("");
  body.querySelectorAll("button").forEach((button) => {
    button.addEventListener("click", () => {
      const pkg = packages.find((item) => item.id === button.dataset.package);
      writeOutput(pkg);
    });
  });
}

function fillPackageSelects() {
  const html = packageOptions();
  ["ringPackage", "blockPackage", "pinPackage", "clientBlockPackage"].forEach((id) => {
    document.querySelector(`#${id}`).innerHTML = html;
  });
}

async function refresh() {
  currentSummary = await api("/api/summary");
  document.querySelector("#shareRoot").textContent = currentSummary.shareRoot;
  renderClients(currentSummary.states || []);
  renderPackages(currentSummary.catalog.packages || []);
  fillPackageSelects();
  writeOutput("Aktualisiert.");
}

async function postForm(form, path) {
  const data = Object.fromEntries(new FormData(form).entries());
  const result = await api(path, {
    method: "POST",
    body: JSON.stringify(data)
  });
  writeOutput(result);
  await refresh();
}

document.querySelector("#refreshBtn").addEventListener("click", () => refresh().catch((error) => writeOutput(error.message)));
document.querySelector("#validateBtn").addEventListener("click", async () => {
  try {
    const result = await api("/api/validate", { method: "POST", body: "{}" });
    writeOutput(result);
  } catch (error) {
    writeOutput(error.message);
  }
});

document.querySelector("#ringForm").addEventListener("submit", (event) => {
  event.preventDefault();
  postForm(event.currentTarget, "/api/catalog/ring").catch((error) => writeOutput(error.message));
});

document.querySelector("#blockForm").addEventListener("submit", (event) => {
  event.preventDefault();
  postForm(event.currentTarget, "/api/catalog/block-version").catch((error) => writeOutput(error.message));
});

document.querySelector("#pinForm").addEventListener("submit", (event) => {
  event.preventDefault();
  postForm(event.currentTarget, "/api/client/pin").catch((error) => writeOutput(error.message));
});

document.querySelector("#clientBlockForm").addEventListener("submit", (event) => {
  event.preventDefault();
  postForm(event.currentTarget, "/api/client/block").catch((error) => writeOutput(error.message));
});

refresh().catch((error) => writeOutput(error.message));
