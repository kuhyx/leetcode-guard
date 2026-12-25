/// The GraphQL documents the guard sends (`_queries.py`).
///
/// LeetCode does not show its schema, so these were copied from a browser and
/// tried on the live site. Python's file says what each one was seen to do.
library;

import 'package:leetcode_guard/guard/files.dart';

/// Every problem, by page. LeetCode does not sort them.
const poolQuery = r'''

query problemsetQuestionList($limit: Int!, $skip: Int!) {
  problemsetQuestionList: questionList(
    categorySlug: ""
    limit: $limit
    skip: $skip
    filters: {}
  ) {
    total: totalNum
    questions: data {
      frontendQuestionId: questionFrontendId
      title
      titleSlug
      difficulty
      acRate
      paidOnly: isPaidOnly
      status
      topicTags {
        name
        slug
      }
    }
  }
}
''';

/// The last accepted answers of a public profile: 20 at most, whatever is
/// asked. An unknown name is an error, not an empty list.
const recentAcQuery = r'''

query recentAcSubmissions($username: String!, $limit: Int!) {
  recentAcSubmissionList(username: $username, limit: $limit) {
    id
    title
    titleSlug
    timestamp
    lang
    langName
    statusDisplay
  }
}
''';

/// The text of one problem. Premium ones answer without it.
const statementQuery = r'''

query questionContent($titleSlug: String!) {
  question(titleSlug: $titleSlug) {
    titleSlug
    title
    difficulty
    content
  }
}
''';

/// Whether the signed-in user solved one problem; null when signed out.
const statusQuery = r'''

query questionStatus($titleSlug: String!) {
  question(titleSlug: $titleSlug) {
    titleSlug
    status
  }
}
''';

/// The cheapest question that only LeetCode answers.
const identityQuery = '''

query identityProbe {
  allQuestionsCount {
    difficulty
    count
  }
}
''';

/// How the progress and the profile query both start.
const solvedCountsHead = r'''

  allQuestionsCount {
    difficulty
    count
  }
  matchedUser(username: $username) {
    submitStatsGlobal {
      acSubmissionNum {
        difficulty
        count
''';

/// How many problems of each difficulty there are, and are solved.
const progressQuery =
    '\nquery progress(\$username: String!) {'
    '$solvedCountsHead'
    '''
      }
    }
  }
}
''';

/// How many accepted answers LeetCode gives at once.
const recentAcLimit = 20;

/// What [poolQuery] is asked with.
Json poolVariables({required int skip, required int limit}) => {
  'limit': limit,
  'skip': skip,
};

/// What [recentAcQuery] is asked with.
Json recentAcVariables(String username) => {
  'username': username,
  'limit': recentAcLimit,
};

/// What [progressQuery] is asked with.
Json progressVariables(String username) => {'username': username};

/// What [statementQuery] and [statusQuery] are asked with.
Json slugVariables(String slug) => {'titleSlug': slug};

/// The question in the answer to either; null when there is none, which an
/// old session and a broken answer have in common.
Json? questionOf(Object? data) =>
    data is Json && data['question'] is Json ? data['question']! as Json : null;
