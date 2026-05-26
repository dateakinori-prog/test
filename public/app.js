const state = {
  category: localStorage.getItem("dd-category") || "all",
  range: localStorage.getItem("dd-range") || "today",
  query: "",
  payload: null,
  loading: false
};

const els = {
  todayLabel: document.querySelector("#todayLabel"),
  refreshButton: document.querySelector("#refreshButton"),
  searchInput: document.querySelector("#searchInput"),
  visibleCount: document.querySelector("#visibleCount"),
  sourceCount: document.querySelector("#sourceCount"),
  lastUpdated: document.querySelector("#lastUpdated"),
  topicList: document.querySelector("#topicList"),
  sourceList: document.querySelector("#sourceList"),
  stateLine: document.querySelector("#stateLine"),
  newsList: document.querySelector("#newsList"),
  template: document.querySelector("#articleTemplate")
};

const labels = {
  all: "全部",
  politics: "政治",
  economy: "经济"
};

const stopwords = new Set([
  "eine", "einer", "eines", "einen", "der", "die", "das", "und", "oder", "aber", "auch", "auf", "aus",
  "bei", "mit", "nach", "von", "vor", "zur", "zum", "den", "dem", "des", "ist", "sind", "fuer", "für",
  "mehr", "nicht", "sich", "ueber", "über", "will", "soll", "sagt", "neue", "neuer", "neues", "gibt",
  "germany", "german", "news", "the", "and", "for", "with", "from", "that", "this", "has", "have",
  "deutschland", "deutsche", "deutschen"
]);

function formatToday() {
  els.todayLabel.textContent = new Intl.DateTimeFormat("zh-CN", {
    weekday: "long",
    month: "long",
    day: "numeric"
  }).format(new Date());
}

function setActiveButtons() {
  document.querySelectorAll("[data-category]").forEach((button) => {
    const active = button.dataset.category === state.category;
    button.classList.toggle("is-active", active);
    button.setAttribute("aria-pressed", String(active));
  });

  document.querySelectorAll("[data-range]").forEach((button) => {
    const active = button.dataset.range === state.range;
    button.classList.toggle("is-active", active);
    button.setAttribute("aria-pressed", String(active));
  });
}

function startOfToday() {
  const date = new Date();
  date.setHours(0, 0, 0, 0);
  return date;
}

function inRange(item) {
  if (state.range === "all") return true;
  const published = new Date(item.publishedAt);
  if (Number.isNaN(published.getTime())) return true;

  if (state.range === "today") {
    return published >= startOfToday();
  }

  const weekAgo = new Date();
  weekAgo.setDate(weekAgo.getDate() - 7);
  return published >= weekAgo;
}

function matchesQuery(item) {
  const query = state.query.trim().toLowerCase();
  if (!query) return true;
  const haystack = [
    item.title,
    item.summary,
    item.source?.name,
    labels[item.category]
  ].join(" ").toLowerCase();
  return haystack.includes(query);
}

function visibleItems() {
  const items = state.payload?.items || [];
  return items.filter((item) => {
    const categoryOk = state.category === "all" || item.category === state.category;
    return categoryOk && inRange(item) && matchesQuery(item);
  });
}

function formatTime(value) {
  const date = new Date(value);
  if (Number.isNaN(date.getTime())) return "";
  return new Intl.DateTimeFormat("zh-CN", {
    month: "2-digit",
    day: "2-digit",
    hour: "2-digit",
    minute: "2-digit"
  }).format(date);
}

function relativeRefresh(value) {
  const date = new Date(value);
  if (Number.isNaN(date.getTime())) return "--";
  const minutes = Math.max(0, Math.round((Date.now() - date.getTime()) / 60000));
  if (minutes < 1) return "刚刚";
  if (minutes < 60) return `${minutes} 分钟前`;
  return `${Math.round(minutes / 60)} 小时前`;
}

function clearNode(node) {
  while (node.firstChild) {
    node.removeChild(node.firstChild);
  }
}

function renderMetrics(items) {
  els.visibleCount.textContent = String(items.length);
  const okSources = (state.payload?.feeds || []).filter((feed) => feed.ok).length;
  els.sourceCount.textContent = String(okSources);
  els.lastUpdated.textContent = relativeRefresh(state.payload?.generatedAt);
}

function renderSources() {
  clearNode(els.sourceList);
  const feeds = state.payload?.feeds || [];
  feeds.forEach((feed) => {
    const row = document.createElement("div");
    row.className = "source-item";
    row.title = feed.message || feed.name;

    const dot = document.createElement("span");
    dot.className = `source-dot ${feed.ok ? "ok" : ""}`;
    dot.setAttribute("aria-hidden", "true");

    const name = document.createElement("strong");
    name.textContent = feed.name;

    const count = document.createElement("span");
    count.textContent = feed.ok ? String(feed.count) : "失败";

    row.append(dot, name, count);
    els.sourceList.appendChild(row);
  });
}

function wordsFrom(item) {
  return `${item.title || ""} ${item.summary || ""}`
    .toLowerCase()
    .replace(/[^\p{L}\p{N}\s-]/gu, " ")
    .split(/\s+/)
    .map((word) => word.replace(/^-+|-+$/g, ""))
    .filter((word) => word.length > 3 && !stopwords.has(word));
}

function renderTopics(items) {
  clearNode(els.topicList);
  const counts = new Map();
  items.forEach((item) => {
    wordsFrom(item).forEach((word) => counts.set(word, (counts.get(word) || 0) + 1));
  });

  const topics = [...counts.entries()]
    .sort((a, b) => b[1] - a[1])
    .slice(0, 9);

  if (topics.length === 0) {
    const empty = document.createElement("div");
    empty.className = "topic";
    empty.textContent = "暂无";
    els.topicList.appendChild(empty);
    return;
  }

  topics.forEach(([word, count]) => {
    const row = document.createElement("div");
    row.className = "topic";
    const label = document.createElement("strong");
    label.textContent = word;
    const value = document.createElement("span");
    value.textContent = String(count);
    row.append(label, value);
    els.topicList.appendChild(row);
  });
}

function fallbackLetter(item) {
  if (item.category === "politics") return "P";
  if (item.category === "economy") return "E";
  return "D";
}

function renderArticles(items) {
  clearNode(els.newsList);

  items.forEach((item) => {
    const node = els.template.content.firstElementChild.cloneNode(true);
    node.dataset.category = item.category;

    const visual = node.querySelector(".visual");
    visual.href = item.url || "#";
    visual.textContent = fallbackLetter(item);
    if (item.imageUrl) {
      visual.classList.add("has-image");
      visual.style.backgroundImage = `url("${item.imageUrl.replace(/"/g, "%22")}")`;
      visual.textContent = "";
    }

    const category = node.querySelector(".category-pill");
    category.textContent = labels[item.category] || "新闻";

    node.querySelector(".source-name").textContent = item.source?.name || "未知来源";

    const time = node.querySelector("time");
    time.dateTime = item.publishedAt || "";
    time.textContent = formatTime(item.publishedAt);

    const titleLink = node.querySelector("h2 a");
    titleLink.href = item.url || "#";
    titleLink.textContent = item.title || "无标题";

    const summary = node.querySelector("p");
    summary.textContent = item.summary || "此来源没有提供摘要。";

    els.newsList.appendChild(node);
  });
}

function renderState(items) {
  if (state.loading) {
    els.stateLine.textContent = "正在加载新闻...";
    return;
  }

  if (!state.payload) {
    els.stateLine.textContent = "请通过本地服务打开 http://localhost:8765。";
    return;
  }

  const failed = (state.payload.feeds || []).filter((feed) => !feed.ok).length;
  const suffix = failed > 0 ? `，${failed} 个来源暂时不可用` : "";
  els.stateLine.textContent = items.length > 0 ? `已按当前条件筛选${suffix}` : `当前条件下没有新闻${suffix}`;
}

function render() {
  setActiveButtons();
  const items = visibleItems();
  renderMetrics(items);
  renderSources();
  renderTopics(items);
  renderArticles(items);
  renderState(items);
}

async function loadNews(force = false) {
  state.loading = true;
  els.refreshButton.classList.add("is-loading");
  renderState([]);

  try {
    const response = await fetch(`/api/news${force ? "?refresh=1" : ""}`, {
      headers: { "Accept": "application/json" }
    });
    if (!response.ok) {
      throw new Error(`HTTP ${response.status}`);
    }
    state.payload = await response.json();
  }
  catch (error) {
    state.payload = {
      generatedAt: new Date().toISOString(),
      feeds: [],
      items: []
    };
    els.stateLine.textContent = `加载失败：${error.message}`;
  }
  finally {
    state.loading = false;
    els.refreshButton.classList.remove("is-loading");
    render();
  }
}

document.querySelectorAll("[data-category]").forEach((button) => {
  button.addEventListener("click", () => {
    state.category = button.dataset.category;
    localStorage.setItem("dd-category", state.category);
    render();
  });
});

document.querySelectorAll("[data-range]").forEach((button) => {
  button.addEventListener("click", () => {
    state.range = button.dataset.range;
    localStorage.setItem("dd-range", state.range);
    render();
  });
});

els.searchInput.addEventListener("input", (event) => {
  state.query = event.target.value;
  render();
});

els.refreshButton.addEventListener("click", () => loadNews(true));

formatToday();
setActiveButtons();
loadNews();

