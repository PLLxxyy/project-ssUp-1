// 必须在导入任何 src 模块之前设置环境变量（本模块最先被求值）
// 使用独立的测试数据库，避免污染开发数据
process.env.MONGODB_URI =
  process.env.TEST_MONGODB_URI ||
  'mongodb://admin:admin123@127.0.0.1:22003/exam_system_test?authSource=admin';
