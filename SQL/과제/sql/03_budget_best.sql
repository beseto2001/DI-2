-- ---------------------------------------------------------------------
-- 추천 시스템 3. 예산별 베스트
--   실제 결제 가격(할인가)으로 예산 구간 4개를 나누고,
--   구간마다 신뢰도 보정 평점 상위 상품 3개를 추천한다.
--   한 카테고리가 구간을 독식하지 않도록 카테고리당 1개만 뽑는다.
-- ---------------------------------------------------------------------
WITH
-- 1. 예산 구간 (할인가 기준, 변형 상품 제외)
priced AS (
  SELECT product_id, product_name, category_leaf,
         discounted_price, actual_price, rating, rating_count,
         CASE
           WHEN discounted_price <   500 THEN '1. ₹500 미만'
           WHEN discounted_price <  2000 THEN '2. ₹500~2,000'
           WHEN discounted_price < 10000 THEN '3. ₹2,000~10,000'
           ELSE                               '4. ₹10,000 이상'
         END AS budget
  FROM products
  WHERE is_variant_rep
),

-- 2. 품질 점수: 신뢰도 보정 평점 (리뷰가 적은 상품의 평점을 전체 평균 쪽으로 보정)
stats AS (
  SELECT AVG(rating) AS c, MEDIAN(rating_count) AS m FROM products
),
scored AS (
  SELECT p.budget, p.product_name, p.category_leaf,
         p.discounted_price, p.actual_price, p.rating, p.rating_count,
         (p.rating_count * p.rating + s.m * s.c) / (p.rating_count + s.m) AS adj_rating
  FROM priced AS p
  CROSS JOIN stats AS s
),

-- 3. 구간 × 카테고리 안에서 1위만 남김 (카테고리 다양성)
cat_best AS (
  SELECT budget, product_name, category_leaf,
         discounted_price, actual_price, rating, rating_count, adj_rating,
         ROW_NUMBER() OVER (PARTITION BY budget, category_leaf
                            ORDER BY adj_rating DESC) AS cat_rk
  FROM scored
),

-- 4. 구간 안에서 순위
ranked AS (
  SELECT budget, product_name, category_leaf,
         discounted_price, actual_price, rating, rating_count, adj_rating,
         ROW_NUMBER() OVER (PARTITION BY budget ORDER BY adj_rating DESC) AS rk
  FROM cat_best
  WHERE cat_rk = 1
)

-- 5. 구간마다 상위 3개
SELECT budget                  AS "예산",
       rk                      AS "순위",
       LEFT(product_name, 50)  AS "추천상품",
       category_leaf           AS "카테고리",
       discounted_price        AS "할인가",
       actual_price            AS "정가",
       rating,
       rating_count,
       ROUND(adj_rating, 3)   AS "보정평점"
FROM ranked
WHERE rk <= 3
ORDER BY budget, rk;
