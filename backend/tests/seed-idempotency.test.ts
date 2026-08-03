import './env-seed';
import { test, before, after } from 'node:test';
import assert from 'node:assert/strict';
import mongoose from 'mongoose';
import { connectDatabase, disconnectDatabase } from '../src/config/database';
import { runSeed } from '../src/seed';
import { User } from '../src/models/User';
import { Question } from '../src/models/Question';
import { Exam } from '../src/models/Exam';
import { ExamRecord } from '../src/models/ExamRecord';
import { WrongQuestion } from '../src/models/WrongQuestion';

before(async () => {
  await connectDatabase();
  assert.equal(mongoose.connection.readyState, 1, 'MongoDB 未就绪，请先启动依赖或设置 TEST_MONGODB_URI');

  // 测试专用库，开始前清空以保证可重复
  await mongoose.connection.db!.dropDatabase();
});

after(async () => {
  await disconnectDatabase();
});

const counts = async () => ({
  users: await User.countDocuments(),
  questions: await Question.countDocuments(),
  exams: await Exam.countDocuments(),
  examRecords: await ExamRecord.countDocuments(),
  wrongQuestions: await WrongQuestion.countDocuments(),
});

test('首次初始化创建账号、题目与考试', async () => {
  await runSeed();
  const c = await counts();
  assert.equal(c.users, 2);
  assert.equal(c.questions, 20);
  assert.equal(c.exams, 1);
});

test('模拟产生考试记录与错题本数据', async () => {
  const student = await User.findOne({ role: 'student' });
  const question = await Question.findOne();
  const exam = await Exam.findOne();
  assert.ok(student && question && exam);

  const record = await ExamRecord.create({
    examId: exam._id,
    studentId: student._id,
    answers: [{ questionId: question._id, answer: 'A', score: 0, isCorrect: false }],
    totalScore: exam.totalScore,
    obtainedScore: 0,
    status: 'submitted',
    submittedAt: new Date(),
  });

  await WrongQuestion.create({
    studentId: student._id,
    questionId: question._id,
    examRecordId: record._id,
    userAnswer: 'A',
  });

  const c = await counts();
  assert.equal(c.examRecords, 1);
  assert.equal(c.wrongQuestions, 1);
});

test('重复执行初始化不重复建账号题目', async () => {
  await runSeed();
  await runSeed();
  const c = await counts();
  assert.equal(c.users, 2);
  assert.equal(c.questions, 20);
  assert.equal(c.exams, 1);
});

test('重复执行初始化不清空考试记录与错题本', async () => {
  const c = await counts();
  assert.equal(c.examRecords, 1);
  assert.equal(c.wrongQuestions, 1);
});
