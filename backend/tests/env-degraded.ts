// 必须在导入任何 src 模块之前设置环境变量（本模块最先被求值）
process.env.MONGODB_URI = 'mongodb://127.0.0.1:1/exam_system_test';
process.env.REDIS_URL = 'redis://127.0.0.1:1';
