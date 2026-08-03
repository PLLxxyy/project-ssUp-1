import dotenv from 'dotenv';
import { connectDatabase, disconnectDatabase } from './config/database';
import { User, IUserDocument } from './models/User';
import { Question } from './models/Question';
import { Exam } from './models/Exam';
import { config } from './config';

dotenv.config();

const subjects = ['高等数学', '线性代数', '数据结构', '计算机网络'];
const knowledgePoints = {
  '高等数学': ['极限', '导数', '积分', '微分方程'],
  '线性代数': ['矩阵', '行列式', '特征值', '向量空间'],
  '数据结构': ['数组', '链表', '树', '图', '排序'],
  '计算机网络': ['OSI模型', 'TCP/IP', 'HTTP', '路由'],
};

const sampleQuestions = [
  {
    type: 'single' as const,
    content: '下列哪个不是JavaScript的基本数据类型？',
    options: [
      { key: 'A', content: 'String', isCorrect: false },
      { key: 'B', content: 'Number', isCorrect: false },
      { key: 'C', content: 'Array', isCorrect: true },
      { key: 'D', content: 'Boolean', isCorrect: false },
    ],
    answer: 'C',
    score: 2,
  },
  {
    type: 'single' as const,
    content: '在JavaScript中，typeof null 的返回值是什么？',
    options: [
      { key: 'A', content: 'null', isCorrect: false },
      { key: 'B', content: 'undefined', isCorrect: false },
      { key: 'C', content: 'object', isCorrect: true },
      { key: 'D', content: 'boolean', isCorrect: false },
    ],
    answer: 'C',
    score: 2,
  },
  {
    type: 'multiple' as const,
    content: '以下哪些是HTTP请求方法？',
    options: [
      { key: 'A', content: 'GET', isCorrect: true },
      { key: 'B', content: 'POST', isCorrect: true },
      { key: 'C', content: 'PUSH', isCorrect: false },
      { key: 'D', content: 'DELETE', isCorrect: true },
    ],
    answer: ['A', 'B', 'D'],
    score: 3,
  },
  {
    type: 'truefalse' as const,
    content: 'JavaScript是一种强类型语言。',
    answer: 'false',
    score: 2,
  },
  {
    type: 'truefalse' as const,
    content: 'HTML5引入了localStorage用于本地存储。',
    answer: 'true',
    score: 2,
  },
  {
    type: 'fill' as const,
    content: 'CSS中用于设置元素外边距的属性是______。',
    answer: 'margin',
    score: 2,
  },
  {
    type: 'fill' as const,
    content: 'JavaScript中声明常量使用的关键字是______。',
    answer: 'const',
    score: 2,
  },
  {
    type: 'essay' as const,
    content: '请简述React中虚拟DOM的工作原理及其优势。',
    answer: '虚拟DOM是React的核心概念...',
    score: 10,
  },
];

const difficulties: Array<'easy' | 'medium' | 'hard'> = ['easy', 'medium', 'hard'];

export type SeedResult = {
  teachersUpserted: number;
  studentsUpserted: number;
  questionsUpserted: number;
  questionsInserted: number;
  examsUpserted: number;
  examsInserted: number;
};

const typeLabel = (type: string): string => {
  switch (type) {
    case 'single':
      return '单选';
    case 'multiple':
      return '多选';
    case 'truefalse':
      return '判断';
    case 'fill':
      return '填空';
    case 'essay':
      return '简答';
    default:
      return '题目';
  }
};

const upsertUser = async (
  email: string,
  password: string,
  name: string,
  role: 'teacher' | 'student',
): Promise<{ user: IUserDocument; created: boolean }> => {
  const existing = await User.findOne({ email });
  if (existing) {
    return { user: existing, created: false };
  }
  const created = await User.create({ name, email, password, role });
  return { user: created as unknown as IUserDocument, created: true };
};

export const runSeed = async (): Promise<SeedResult> => {
  const result: SeedResult = {
    teachersUpserted: 0,
    studentsUpserted: 0,
    questionsUpserted: 0,
    questionsInserted: 0,
    examsUpserted: 0,
    examsInserted: 0,
  };

  await connectDatabase();

  const teacherResult = await upsertUser(
    config.defaultTeacher.email,
    config.defaultTeacher.password,
    '张老师',
    'teacher',
  );
  result.teachersUpserted = 1;
  if (teacherResult.created) {
    console.log('创建教师用户:', teacherResult.user.email);
  } else {
    console.log('教师用户已存在，跳过:', teacherResult.user.email);
  }

  const studentResult = await upsertUser(
    config.defaultStudent.email,
    config.defaultStudent.password,
    '李同学',
    'student',
  );
  result.studentsUpserted = 1;
  if (studentResult.created) {
    console.log('创建学生用户:', studentResult.user.email);
  } else {
    console.log('学生用户已存在，跳过:', studentResult.user.email);
  }

  const questionOps = [];
  let questionIndex = 0;
  for (const subject of subjects) {
    const points = knowledgePoints[subject as keyof typeof knowledgePoints];
    for (let i = 0; i < 5; i++) {
      const template = sampleQuestions[questionIndex % sampleQuestions.length];
      questionIndex++;
      const fullContent = `【${subject}】${template.content}`;
      const difficulty = difficulties[(questionIndex + subject.length + i) % difficulties.length];
      const knowledgePoint = points[(questionIndex + i) % points.length];

      questionOps.push({
        updateOne: {
          filter: { content: fullContent },
          update: {
            $setOnInsert: {
              type: template.type,
              subject,
              knowledgePoints: [knowledgePoint],
              difficulty,
              score: template.score,
              content: fullContent,
              options: template.options,
              answer: template.answer,
              explanation: `这是${typeLabel(template.type)}题的解析。`,
              createdBy: teacherResult.user._id,
            },
          },
          upsert: true,
        },
      });
    }
  }

  const questionBulk = await Question.bulkWrite(questionOps, { ordered: false });
  result.questionsUpserted = questionOps.length;
  result.questionsInserted = questionBulk.upsertedCount ?? 0;
  console.log(`题目 upsert 完成: 共 ${questionOps.length} 条，新增 ${result.questionsInserted} 条`);

  const existingQuestions = await Question.find({
    content: { $in: questionOps.map((op) => op.updateOne.filter.content) },
  }).sort({ createdAt: 1, _id: 1 });

  const firstTen = existingQuestions.slice(0, 10);
  const totalScore = firstTen.reduce((sum, q) => sum + q.score, 0);
  const now = new Date();
  const examTitle = '前端技术综合测试';

  const examBulk = await Exam.bulkWrite([
    {
      updateOne: {
        filter: { title: examTitle },
        update: {
          $setOnInsert: {
            title: examTitle,
            description: '本测试包含HTML、CSS、JavaScript等前端核心知识点，时间为60分钟。',
            subject: '数据结构',
            totalScore,
            duration: 60,
            startTime: new Date(now.getTime() - 24 * 60 * 60 * 1000),
            endTime: new Date(now.getTime() + 7 * 24 * 60 * 60 * 1000),
            status: 'published',
            shuffleQuestions: true,
            shuffleOptions: true,
            questions: firstTen.map((q, index) => ({
              questionId: q._id,
              order: index + 1,
              score: q.score,
            })),
            createdBy: teacherResult.user._id,
          },
        },
        upsert: true,
      },
    },
  ]);

  result.examsUpserted = 1;
  result.examsInserted = examBulk.upsertedCount ?? 0;
  if (result.examsInserted > 0) {
    console.log('创建考试:', examTitle);
  } else {
    console.log('考试已存在，跳过:', examTitle);
  }

  console.log('数据库初始化完成（幂等执行，未删除任何考试记录与错题本）！');
  console.log('教师账号:', teacherResult.user.email, '密码:', config.defaultTeacher.password);
  console.log('学生账号:', studentResult.user.email, '密码:', config.defaultStudent.password);

  return result;
};

if (require.main === module) {
  runSeed()
    .then(async () => {
      await disconnectDatabase();
      process.exit(0);
    })
    .catch(async (error) => {
      console.error('初始化失败:', error);
      try {
        await disconnectDatabase();
      } catch {
        // ignore
      }
      process.exit(1);
    });
}
