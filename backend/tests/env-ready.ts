// 必须在导入任何 src 模块之前设置环境变量（本模块最先被求值）
// 指向真实依赖，可用 TEST_MONGODB_URI / TEST_REDIS_URL 覆盖
process.env.MONGODB_URI =
  process.env.TEST_MONGODB_URI ||
  'mongodb://admin:admin123@127.0.0.1:22003/exam_system_test?authSource=admin';
process.env.REDIS_URL = process.env.TEST_REDIS_URL || 'redis://127.0.0.1:22004';
