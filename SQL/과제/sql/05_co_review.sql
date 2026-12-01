-- ---------------------------------------------------------------------
-- 추천 시스템 5. 카테고리 단위 협업 필터링 (보완재 추천)
--   2명 이상의 유저가 함께 리뷰한 말단 카테고리 쌍을 연관 관계로 보고,
--   연관 카테고리에서 신뢰도 보정 평점 상위 3개 상품을 추천한다.
--   상품 단위 교차 리뷰는 대부분 1명뿐이라 카테고리 단위로 모았다.
-- ---------------------------------------------------------------------
WITH
-- 1. 유저별로 리뷰한 말단 카테고리 (변형 상품은 user_product 에서 이미 제외됨)
user_cat_all AS (
  SELECT DISTINCT u.user_id, p.category_leaf
  FROM user_product AS u
  JOIN products     AS p USING (product_id)
),
-- 연관도는 "2개 이상 카테고리를 리뷰한 유저" 안에서만 계산한다.
-- 유저 대부분(약 97%)은 상품 1개만 리뷰해서, 전체 유저를 분모로 쓰면 큰 카테고리의 lift가 1 미만으로 왜곡된다.
user_cat AS (
  SELECT user_id, category_leaf
  FROM (
    SELECT user_id, category_leaf,
           COUNT(*) OVER (PARTITION BY user_id) AS n_cat   -- 유저가 리뷰한 카테고리 수
    FROM user_cat_all
  )
  WHERE n_cat >= 2
),
cat_users AS (                       -- 카테고리별 리뷰 유저 수 (다중 카테고리 유저 기준)
  SELECT category_leaf, COUNT(*) AS n_users
  FROM user_cat
  GROUP BY category_leaf
),
total AS (                           -- 다중 카테고리 유저 수 (lift 계산용)
  SELECT COUNT(DISTINCT user_id) AS n FROM user_cat
),

-- 2. 카테고리 쌍별 동시 리뷰 유저 수 (A→B, B→A 양방향)
cat_pairs AS (
  SELECT a.category_leaf AS src_leaf,
         b.category_leaf AS dst_leaf,
         COUNT(*)        AS co_users
  FROM user_cat AS a
  JOIN user_cat AS b
    ON a.user_id = b.user_id
   AND a.category_leaf <> b.category_leaf   -- 같은 카테고리(대체재)는 제외
  GROUP BY 1, 2
),

-- 3. 연관도 지표: 2명 이상이 함께 리뷰한 쌍만 사용 (1명은 우연일 가능성이 큼)
assoc AS (
  SELECT cp.src_leaf,
         cp.dst_leaf,
         cp.co_users,
         ROUND(cp.co_users / ca.n_users, 3)                   AS confidence, -- A 리뷰 유저 중 B도 리뷰한 비율
         ROUND(cp.co_users * t.n / (ca.n_users * cb.n_users), 1) AS lift   -- 우연 대비 몇 배 자주 함께 나오는지
  FROM cat_pairs AS cp
  JOIN cat_users AS ca ON ca.category_leaf = cp.src_leaf
  JOIN cat_users AS cb ON cb.category_leaf = cp.dst_leaf
  CROSS JOIN total AS t
  WHERE cp.co_users >= 2
),

-- 4. 추천 후보 상품의 품질 점수: 신뢰도 보정 평점
--    리뷰 수가 적은 상품의 평점은 전체 평균 쪽으로 끌어당긴다.
stats AS (
  SELECT AVG(rating) AS c, MEDIAN(rating_count) AS m FROM products
),
scored AS (
  SELECT p.product_id, p.product_name, p.category_leaf,
         p.discounted_price, p.rating, p.rating_count,
         (p.rating_count * p.rating + s.m * s.c) / (p.rating_count + s.m) AS adj_rating
  FROM products AS p
  CROSS JOIN stats AS s
  WHERE p.is_variant_rep
),

-- 5. 연관 카테고리마다 점수 상위 상품
recs AS (
  SELECT a.src_leaf, a.dst_leaf, a.co_users, a.confidence, a.lift,
         s.product_id, s.product_name, s.discounted_price,
         s.rating, s.rating_count, ROUND(s.adj_rating, 3) AS adj_rating,
         ROW_NUMBER() OVER (PARTITION BY a.src_leaf, a.dst_leaf
                            ORDER BY s.adj_rating DESC) AS rk
  FROM assoc  AS a
  JOIN scored AS s ON s.category_leaf = a.dst_leaf
)

SELECT src_leaf      AS "보고있는_카테고리",
       dst_leaf      AS "추천_카테고리",
       co_users      AS "동시리뷰_유저",
       confidence,
       lift,
       rk            AS "순위",
       LEFT(product_name, 50) AS "추천상품",
       discounted_price AS "할인가",
       rating,
       rating_count,
       adj_rating    AS "보정평점"
FROM recs
WHERE rk <= 3
ORDER BY co_users DESC, lift DESC, src_leaf, dst_leaf, rk;


-- =====================================================================
-- [탐색 쿼리] 설계 근거 확인용. 실습창에서는 위 메인 쿼리와 따로 하나씩 실행한다.
-- =====================================================================

-- ---------------------------------------------------------------------
-- 탐색 1. 교차 리뷰 상품 쌍
--   같은 유저가 함께 리뷰한 상품 쌍과 교차 리뷰 유저 수.
--   다른 카테고리 쌍은 모두 1명뿐이라 상품 단위 대신 카테고리 단위로 설계했다.
-- ---------------------------------------------------------------------
WITH pairs AS (
  SELECT a.product_id AS p1,
         b.product_id AS p2,
         COUNT(*)     AS co_reviewers          -- 두 상품을 모두 리뷰한 유저 수
  FROM user_product AS a
  JOIN user_product AS b
    ON a.user_id = b.user_id
   AND a.product_id < b.product_id            -- (A,B)와 (B,A) 중복 방지
  GROUP BY 1, 2
)
SELECT pr.co_reviewers                                   AS "교차리뷰_유저수",
       CASE WHEN x.category_leaf = y.category_leaf
            THEN '같은 카테고리' ELSE '다른 카테고리' END AS "관계",
       LEFT(x.product_name, 45) AS "상품A", x.category_leaf AS "카테고리A",
       LEFT(y.product_name, 45) AS "상품B", y.category_leaf AS "카테고리B"
FROM pairs    AS pr
JOIN products AS x ON x.product_id = pr.p1
JOIN products AS y ON y.product_id = pr.p2
ORDER BY pr.co_reviewers DESC, "관계", "상품A";


-- ---------------------------------------------------------------------
-- 탐색 2. 대분류 교차표 (셀 값 = 두 카테고리를 모두 리뷰한 유저 수)
-- ---------------------------------------------------------------------
WITH up AS (
  SELECT u.user_id, u.product_id, p.category_top AS cat
  FROM user_product AS u
  JOIN products     AS p USING (product_id)
),
pair_users AS (                       -- 같은 유저가 리뷰한 서로 다른 상품 쌍 → 카테고리 쌍 (양방향)
  SELECT DISTINCT a.user_id, a.cat AS row_cat, b.cat AS col_cat
  FROM up AS a
  JOIN up AS b
    ON a.user_id = b.user_id
   AND a.product_id <> b.product_id
)
PIVOT pair_users
ON col_cat
USING COUNT(DISTINCT user_id)
GROUP BY row_cat
ORDER BY row_cat;


-- ---------------------------------------------------------------------
-- 탐색 3. 말단 카테고리 교차표
--   다른 카테고리와 2명 이상 교차 리뷰된 카테고리만 행·열로 쓴다.
-- ---------------------------------------------------------------------
WITH up AS (
  SELECT u.user_id, u.product_id, p.category_leaf AS cat
  FROM user_product AS u
  JOIN products     AS p USING (product_id)
),
pair_users AS (
  SELECT DISTINCT a.user_id, a.cat AS row_cat, b.cat AS col_cat
  FROM up AS a
  JOIN up AS b
    ON a.user_id = b.user_id
   AND a.product_id <> b.product_id
),
linked AS (                           -- 다른 카테고리와 2명 이상 겹치는 카테고리
  SELECT row_cat AS cat
  FROM pair_users
  WHERE row_cat <> col_cat
  GROUP BY row_cat, col_cat
  HAVING COUNT(DISTINCT user_id) >= 2
),
filtered AS (
  SELECT *
  FROM pair_users
  WHERE row_cat IN (SELECT cat FROM linked)
    AND col_cat IN (SELECT cat FROM linked)
)
PIVOT filtered
ON col_cat
USING COUNT(DISTINCT user_id)
GROUP BY row_cat
ORDER BY row_cat;
