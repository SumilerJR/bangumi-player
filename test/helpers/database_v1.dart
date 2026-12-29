/// 固定初版五张表的结构，避免用当前模型建库时提前带入待迁移的表或列。
const databaseV1Schema = '''
  CREATE TABLE library_folders (
    id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT,
    path TEXT NOT NULL UNIQUE,
    name TEXT NOT NULL,
    last_scanned_at INTEGER
  );
  CREATE TABLE anime_subjects (
    id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT,
    bgm_subject_id INTEGER UNIQUE,
    dandan_anime_id INTEGER,
    title TEXT NOT NULL,
    title_cn TEXT,
    cover_url TEXT,
    total_episodes INTEGER,
    collection_type INTEGER,
    updated_at INTEGER NOT NULL DEFAULT (strftime('%s', 'now'))
  );
  CREATE TABLE local_media_files (
    id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT,
    folder_id INTEGER REFERENCES library_folders(id) ON DELETE SET NULL,
    file_path TEXT NOT NULL UNIQUE,
    file_name TEXT NOT NULL,
    file_size INTEGER NOT NULL,
    file_hash16mb TEXT NOT NULL,
    duration_ms INTEGER NOT NULL DEFAULT 0,
    last_position_ms INTEGER NOT NULL DEFAULT 0,
    dandan_anime_id INTEGER,
    dandan_episode_id INTEGER,
    bgm_subject_id INTEGER,
    bgm_episode_id INTEGER,
    episode_sort REAL,
    match_source TEXT NOT NULL DEFAULT 'auto',
    bgm_synced INTEGER NOT NULL DEFAULT 0 CHECK (bgm_synced IN (0, 1)),
    last_played_at INTEGER
  );
  CREATE TABLE danmaku_cache (
    dandan_episode_id INTEGER NOT NULL PRIMARY KEY,
    comments_json TEXT NOT NULL,
    comment_count INTEGER NOT NULL,
    fetched_at INTEGER NOT NULL DEFAULT (strftime('%s', 'now'))
  );
  CREATE TABLE sync_queue (
    id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT,
    media_file_id INTEGER NOT NULL,
    bgm_subject_id INTEGER NOT NULL,
    bgm_episode_id INTEGER NOT NULL,
    target_type INTEGER NOT NULL DEFAULT 2,
    retry_count INTEGER NOT NULL DEFAULT 0,
    status TEXT NOT NULL DEFAULT 'pending',
    created_at INTEGER NOT NULL DEFAULT (strftime('%s', 'now'))
  );
  PRAGMA user_version = 1;
''';
