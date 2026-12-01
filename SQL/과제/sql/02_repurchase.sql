-- ---------------------------------------------------------------------
-- 추천 시스템 2. 또 사고 싶은 상품 (재구매 의향)
--   리뷰에 "다시 샀다 / 또 살 것이다"라는 표현이 있는 상품을 찾아 추천한다.
--   재구매는 평점보다 강한 만족 신호다.
--   'second time', 'buy another' 같은 단어는 "두 번째 충전", "다른 케이블을 사야 했다"
--   같은 오탐이 많아, 재구매 행동을 나타내는 표현만 정규식으로 잡는다.
-- ---------------------------------------------------------------------
WITH
-- 1. 리뷰 본문 소문자화 (변형 상품 제외)
base AS (
  SELECT product_id, product_name, category_leaf,
         discounted_price, actual_price, rating, rating_count,
         lower(review_content) AS txt
  FROM products
  WHERE is_variant_rep
),

-- 2. 재구매 표현이 있는 상품 (부정형 "would not buy again"은 제외)
repurchase AS (
  SELECT product_id, product_name, category_leaf,
         discounted_price, actual_price, rating, rating_count,
         -- 근거 문구: 리뷰에서 처음 잡힌 재구매 표현
         regexp_extract(txt,
           '(buy again|buying again|ordered again|repurchase'
           || '|(bought|buying|getting|purchas[a-z]*)[^.,]{0,20}(second|2nd) time'
           || '|(second|2nd) time (buying|getting|purchasing|ordering)'
           || '|(bought|ordered|get|pick up|buy) another (one|for))', 0) AS evidence
  FROM base
  WHERE regexp_matches(txt,
          '(buy again|buying again|ordered again|repurchase'
          || '|(bought|buying|getting|purchas[a-z]*)[^.,]{0,20}(second|2nd) time'
          || '|(second|2nd) time (buying|getting|purchasing|ordering)'
          || '|(bought|ordered|get|pick up|buy) another (one|for))')
    AND NOT regexp_matches(txt, '(not|never|wont|won''t|wouldnt|wouldn''t) (buy|purchase) again')
),

-- 3. 품질 점수: 신뢰도 보정 평점
stats AS (
  SELECT AVG(rating) AS c, MEDIAN(rating_count) AS m FROM products
)

SELECT LEFT(r.product_name, 50)  AS "추천상품",
       r.category_leaf           AS "카테고리",
       r.discounted_price        AS "할인가",
       r.actual_price            AS "정가",
       r.rating,
       r.rating_count,
       r.evidence                AS "재구매_표현",
       ROUND((r.rating_count * r.rating + s.m * s.c) / (r.rating_count + s.m), 3) AS "보정평점"
FROM repurchase AS r
CROSS JOIN stats AS s
WHERE r.rating >= 4.0
ORDER BY "보정평점" DESC;
