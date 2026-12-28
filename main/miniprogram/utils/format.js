function pad(value) {
  return value < 10 ? `0${value}` : `${value}`;
}

function formatDate(date = new Date()) {
  const target = date instanceof Date ? date : new Date(date);
  return `${target.getFullYear()}-${pad(target.getMonth() + 1)}-${pad(target.getDate())} ${pad(target.getHours())}:${pad(target.getMinutes())}`;
}

function formatShortDate(date = new Date()) {
  const target = date instanceof Date ? date : new Date(date);
  return `${pad(target.getMonth() + 1)}.${pad(target.getDate())} ${pad(target.getHours())}:${pad(target.getMinutes())}`;
}

function durationText(seconds = 0) {
  const total = Number(seconds) || 0;
  const minutes = Math.floor(total / 60);
  const rest = Math.floor(total % 60);
  return `${pad(minutes)}:${pad(rest)}`;
}

function makeId(prefix = "kwils") {
  return `${prefix}_${Date.now()}_${Math.random().toString(16).slice(2, 8)}`;
}

module.exports = {
  formatDate,
  formatShortDate,
  durationText,
  makeId
};
