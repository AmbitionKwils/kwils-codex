const mock = require("./mockData");

const KEYS = {
  recordings: "KWILS_RECORDINGS",
  posts: "KWILS_POSTS",
  gear: "KWILS_GEAR",
  user: "KWILS_USER",
  venues: "KWILS_VENUES"
};

function read(key, fallback) {
  try {
    const value = wx.getStorageSync(key);
    if (value === "" || value === null || value === undefined) return fallback;
    return value;
  } catch (error) {
    return fallback;
  }
}

function write(key, value) {
  wx.setStorageSync(key, value);
  return value;
}

function ensureKey(key, value) {
  const current = read(key, null);
  if (!current) write(key, value);
}

function ensureInitialData() {
  ensureKey(KEYS.user, mock.user);
  ensureKey(KEYS.recordings, mock.recordings);
  ensureKey(KEYS.posts, mock.posts);
  ensureKey(KEYS.gear, mock.gear);
  ensureKey(KEYS.venues, mock.venues);
}

function getUser() {
  ensureInitialData();
  return read(KEYS.user, mock.user);
}

function saveUser(user) {
  return write(KEYS.user, user);
}

function getRecordings() {
  ensureInitialData();
  return read(KEYS.recordings, []);
}

function saveRecordings(items) {
  return write(KEYS.recordings, items);
}

function addRecording(item) {
  const items = [item].concat(getRecordings());
  saveRecordings(items);
  return items;
}

function getPosts() {
  ensureInitialData();
  return read(KEYS.posts, []);
}

function savePosts(items) {
  return write(KEYS.posts, items);
}

function addPost(item) {
  const items = [item].concat(getPosts());
  savePosts(items);
  return items;
}

function getGear() {
  ensureInitialData();
  return read(KEYS.gear, []);
}

function saveGear(items) {
  return write(KEYS.gear, items);
}

function addGear(item) {
  const items = [item].concat(getGear());
  saveGear(items);
  return items;
}

function getVenues() {
  ensureInitialData();
  return read(KEYS.venues, []);
}

module.exports = {
  KEYS,
  ensureInitialData,
  getUser,
  saveUser,
  getRecordings,
  saveRecordings,
  addRecording,
  getPosts,
  savePosts,
  addPost,
  getGear,
  saveGear,
  addGear,
  getVenues
};
