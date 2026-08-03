import assert from 'node:assert';
import { spawn } from 'node:child_process';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import mongoose from 'mongoose';
import app from '../src/app';
import { connectDatabase, disconnectDatabase } from '../src/config/database';
import { getRedisClient, disconnectRedis } from '../src/config/redis';
import { User } from '../src/models/User';
import { Question } from '../src/models/Question';
import { Exam } from '../src/models/Exam';
import { ExamRecord } from '../src/models/ExamRecord';
import { WrongQuestion } from '../src/models/WrongQuestion';

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const backendRoot = path.resolve(__dirname, '..');

const port = process.env.PORT || '21002';
const baseUrl = `http://localhost:${port}`;

let appServer: import('http').Server | null = null;

const wait = (ms: number) => new Promise((r) => setTimeout(r, ms));

const waitForServer = async (url: string, timeoutMs = 15000): Promise<void> => {
  const deadline = Date.now() + timeoutMs;
  while (Date.now() < deadline) {
    try {
      const res = await fetch(url);
      if (res.ok) return;
    } catch {
      // retry
    }
    await wait(300);
  }
  throw new Error(`服务器在 ${timeoutMs}ms 内未就绪: ${url}`);
};

const runSeed = (): Promise<{ code: number; stdout: string; stderr: string }> => {
  return new Promise((resolve, reject) => {
    const npm = process.platform === 'win32' ? 'npm.cmd' : 'npm';
    const child = spawn(npm, ['run', 'seed'], {
      cwd: backendRoot,
      env: { ...process.env },
      stdio: ['ignore', 'pipe', 'pipe'],
    });
    let stdout = '';
    let stderr = '';
    child.stdout.on('data', (d) => (stdout += d.toString()));
    child.stderr.on('data', (d) => (stderr += d.toString()));
    child.on('error', reject);
    child.on('close', (code) => resolve({ code: code ?? -1, stdout, stderr }));
  });
};

const main = async () => {
  process.env.NODE_ENV = 'test';

  await connectDatabase();
  if (mongoose.connection.readyState !== 1) {
    throw new Error('冒烟测试需要 MongoDB 可用');
  }

  const redis = getRedisClient();
  await new Promise<void>((resolve, reject) => {
    const timer = setTimeout(() => reject(new Error('Redis 连接超时')), 10000);
    redis.on('ready', () => {
      clearTimeout(timer);
      resolve();
    });
    redis.on('error', (err) => {
      clearTimeout(timer);
      reject(err);
    });
  });

  appServer = app.listen(Number(port));
  await waitForServer(`${baseUrl}/api/health/live`);

  console.log('\n[1/4] 存活探针 /api/health/live');
  const liveRes = await fetch(`${baseUrl}/api/health/live`);
  assert.strictEqual(liveRes.status, 200, '存活探针应返回 200');
  const liveBody = (await liveRes.json()) as { status: string; uptime: number };
  assert.strictEqual(liveBody.status, 'alive');
  assert.ok(typeof liveBody.uptime === 'number');
  console.log('  ✓ 存活探针返回 200 alive');

  console.log('\n[2/4] 就绪探针 /api/health/ready');
  const readyRes = await fetch(`${baseUrl}/api/health/ready`);
  assert.strictEqual(readyRes.status, 200, '依赖可用时就绪探针应返回 200');
  const readyBody = (await readyRes.json()) as {
    status: string;
    dependencies: {
      mongodb: { status: string; latencyMs?: number };
      redis: { status: string; latencyMs?: number };
    };
  };
  assert.strictEqual(readyBody.status, 'ok');
  assert.strictEqual(readyBody.dependencies.mongodb.status, 'up');
  assert.strictEqual(readyBody.dependencies.redis.status, 'up');
  assert.ok(typeof readyBody.dependencies.mongodb.latencyMs === 'number');
  assert.ok(typeof readyBody.dependencies.redis.latencyMs === 'number');
  console.log('  ✓ 就绪探针返回 200，MongoDB/Redis 均 up');

  console.log('\n[3/4] 首次执行幂等 seed');
  const first = await runSeed();
  assert.strictEqual(first.code, 0, `seed 应成功退出\n${first.stderr}`);
  assert.ok(first.stdout.includes('幂等初始化完成'), `seed 输出异常:\n${first.stdout}`);

  const countsAfterFirst = {
    users: await User.countDocuments(),
    questions: await Question.countDocuments(),
    exams: await Exam.countDocuments(),
  };
  console.log(`  用户=${countsAfterFirst.users} 题目=${countsAfterFirst.questions} 考试=${countsAfterFirst.exams}`);
  assert.ok(countsAfterFirst.users >= 2, '应至少有教师和学生两个账号');
  assert.ok(countsAfterFirst.questions >= 20, '应至少有 20 道题目');
  assert.ok(countsAfterFirst.exams >= 1, '应至少有 1 场考试');

  console.log('\n[4/4] 重复执行 seed 的幂等性与业务数据保护');
  const teacher = await User.findOne({ email: 'teacher@example.com' });
  const student = await User.findOne({ email: 'student@example.com' });
  assert.ok(teacher && student, '教师和学生应存在');

  const sentinelRecord = await ExamRecord.create({
    examId: new mongoose.Types.ObjectId(),
    studentId: student!._id,
    answers: [],
    totalScore: 100,
    obtainedScore: 88,
    status: 'graded',
    submittedAt: new Date(),
  });
  const sentinelWrong = await WrongQuestion.create({
    studentId: student!._id,
    questionId: new mongoose.Types.ObjectId(),
    userAnswer: 'sentinel-answer',
  });
  const sentinelRecordId = sentinelRecord._id.toString();
  const sentinelWrongId = sentinelWrong._id.toString();
  console.log('  已插入哨兵考试记录与错题本');

  const second = await runSeed();
  assert.strictEqual(second.code, 0, `二次 seed 应成功退出\n${second.stderr}`);
  assert.ok(second.stdout.includes('已存在，跳过'), '应跳过已存在的数据');

  const countsAfterSecond = {
    users: await User.countDocuments(),
    questions: await Question.countDocuments(),
    exams: await Exam.countDocuments(),
  };
  console.log(`  用户=${countsAfterSecond.users} 题目=${countsAfterSecond.questions} 考试=${countsAfterSecond.exams}`);
  assert.strictEqual(countsAfterSecond.users, countsAfterFirst.users, '重复 seed 不应增加用户');
  assert.strictEqual(countsAfterSecond.questions, countsAfterFirst.questions, '重复 seed 不应增加题目');
  assert.strictEqual(countsAfterSecond.exams, countsAfterFirst.exams, '重复 seed 不应增加考试');

  const recordStillThere = await ExamRecord.findById(sentinelRecordId);
  const wrongStillThere = await WrongQuestion.findById(sentinelWrongId);
  assert.ok(recordStillThere, '考试记录不应被 seed 清空');
  assert.ok(wrongStillThere, '错题本不应被 seed 清空');
  assert.strictEqual(recordStillThere!.obtainedScore, 88);
  assert.strictEqual(wrongStillThere!.userAnswer, 'sentinel-answer');
  console.log('  ✓ 考试记录与错题本完好保留');

  console.log('\n全部冒烟用例通过 ✅');
};

main()
  .catch((err) => {
    console.error('\n冒烟测试失败 ❌');
    console.error(err);
    process.exitCode = 1;
  })
  .finally(async () => {
    if (appServer) {
      await new Promise<void>((resolve) => appServer!.close(() => resolve()));
    }
    try {
      await disconnectDatabase();
    } catch {
      // ignore
    }
    try {
      await disconnectRedis();
    } catch {
      // ignore
    }
    process.exit(process.exitCode ?? 0);
  });
