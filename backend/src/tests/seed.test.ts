import { test, describe, before, after } from 'node:test';
import assert from 'node:assert/strict';
import { runSeed } from '../seed';
import { connectDatabase, disconnectDatabase } from '../config/database';
import { User } from '../models/User';
import { Question } from '../models/Question';
import { Exam } from '../models/Exam';
import { ExamRecord } from '../models/ExamRecord';
import { WrongQuestion } from '../models/WrongQuestion';
import { config } from '../config';

describe('种子数据幂等性', () => {
  before(async () => {
    process.env.NODE_ENV = process.env.NODE_ENV || 'test';
    await connectDatabase();
  });

  after(async () => {
    await disconnectDatabase();
  });

  test('重复执行 seed 不会重复创建账号、题目、考试，且不清空考试记录与错题本', async () => {
    const first = await runSeed();
    assert.ok(first.teachersUpserted >= 1);
    assert.ok(first.studentsUpserted >= 1);
    assert.ok(first.questionsUpserted >= 20);
    assert.ok(first.examsUpserted >= 1);

    const teacherCountBefore = await User.countDocuments({ role: 'teacher', email: config.defaultTeacher.email });
    const studentCountBefore = await User.countDocuments({ role: 'student', email: config.defaultStudent.email });
    const questionCountBefore = await Question.countDocuments();
    const examCountBefore = await Exam.countDocuments();
    const examRecordCountBefore = await ExamRecord.countDocuments();
    const wrongQuestionCountBefore = await WrongQuestion.countDocuments();

    assert.equal(teacherCountBefore, 1);
    assert.equal(studentCountBefore, 1);
    assert.ok(questionCountBefore >= 20);
    assert.ok(examCountBefore >= 1);

    const second = await runSeed();
    assert.equal(second.questionsInserted, 0, '第二次执行不应新增题目');
    assert.equal(second.examsInserted, 0, '第二次执行不应新增考试');

    const teacherCountAfter = await User.countDocuments({ role: 'teacher', email: config.defaultTeacher.email });
    const studentCountAfter = await User.countDocuments({ role: 'student', email: config.defaultStudent.email });
    const questionCountAfter = await Question.countDocuments();
    const examCountAfter = await Exam.countDocuments();
    const examRecordCountAfter = await ExamRecord.countDocuments();
    const wrongQuestionCountAfter = await WrongQuestion.countDocuments();

    assert.equal(teacherCountAfter, 1, '教师账号不应重复创建');
    assert.equal(studentCountAfter, 1, '学生账号不应重复创建');
    assert.equal(questionCountAfter, questionCountBefore, '题目数量在两次 seed 之间应保持不变');
    assert.equal(examCountAfter, examCountBefore, '考试数量在两次 seed 之间应保持不变');
    assert.ok(examRecordCountAfter >= examRecordCountBefore, '考试记录不应被清空');
    assert.ok(wrongQuestionCountAfter >= wrongQuestionCountBefore, '错题本不应被清空');
  });
});
