-- ---------------------------------------------------------------------
-- 추천 시스템 1. 카테고리 평균보다 유난히 큰 할인
--   [전체 순위 · 카테고리당 최대 2개 · 상위 10개]
--   상품의 할인율에서 소속 카테고리(중분류) 평균 할인율을 뺀 "평균 대비 차이"로
--   전체 상품을 줄 세워 추천한다.
--   카테고리마다 평균 할인율이 14%~66%로 달라, 같은 50% 할인도
--   어떤 카테고리에서는 평범하고 어떤 카테고리에서는 파격이기 때문이다.
--   할인율이 높을수록 평점이 낮아지는 경향(상관 -0.16)이 있어 평점 4.0 이상만 고른다.
-- ---------------------------------------------------------------------
WITH
-- 1. 중분류 카테고리 (변형 상품 제외)
base AS (
  SELECT product_name,
         category_path[2]  AS category_mid,
         discounted_price, actual_price, discount_pct,
         rating, rating_count
  FROM products
  WHERE is_variant_rep
),

-- 2. 카테고리별 평균 할인율 (상품 10개 이상인 카테고리만 사용)
cat_stats AS (
  SELECT category_mid,
         ROUND(AVG(discount_pct)) AS avg_discount
  FROM base
  GROUP BY category_mid
  HAVING COUNT(*) >= 10
),

-- 3. 품질 점수: 신뢰도 보정 평점 (차이가 같을 때 순위 결정용)
stats AS (
  SELECT AVG(rating) AS c, MEDIAN(rating_count) AS m FROM products
),

-- 4. 평균 대비 차이 계산, 카테고리마다 최대 2개까지만 (다양성)
gap AS (
  SELECT b.category_mid, b.product_name,
         b.discounted_price, b.actual_price, b.discount_pct,
         b.rating, b.rating_count,
         cs.avg_discount,
         b.discount_pct - cs.avg_discount AS discount_gap,
         (b.rating_count * b.rating + s.m * s.c) / (b.rating_count + s.m) AS adj_rating,
         ROW_NUMBER() OVER (
           PARTITION BY b.category_mid
           ORDER BY b.discount_pct - cs.avg_discount DESC,
                    (b.rating_count * b.rating + s.m * s.c) / (b.rating_count + s.m) DESC
         ) AS cat_rk
  FROM base AS b
  JOIN cat_stats AS cs ON cs.category_mid = b.category_mid
  CROSS JOIN stats AS s
  WHERE b.rating >= 4.0
),

-- 5. 전체 순위
ranked AS (
  SELECT category_mid, product_name, discounted_price, actual_price,
         discount_pct, avg_discount, discount_gap, rating, rating_count,
         ROW_NUMBER() OVER (ORDER BY discount_gap DESC, adj_rating DESC) AS rk
  FROM gap
  WHERE cat_rk <= 2
)

-- 6. 상위 10개
SELECT rk                         AS "순위",
       category_mid               AS "카테고리",
       LEFT(product_name, 50)     AS "추천상품",
       discounted_price           AS "할인가",
       actual_price               AS "정가",
       discount_pct               AS "할인율",
       avg_discount               AS "카테고리_평균할인율",
       discount_gap               AS "평균대비_차이",
       rating,
       rating_count
FROM ranked
WHERE rk <= 10
ORDER BY rk;
