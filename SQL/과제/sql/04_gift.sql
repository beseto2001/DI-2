-- ---------------------------------------------------------------------
-- 추천 시스템 4. 선물하기 좋은 상품
--   리뷰에 "선물로 샀다/줬다"는 표현이 있는 상품을 모으고,
--   리뷰 속 받는 사람(아이·부모님·가족/친구)으로 태그를 붙여 추천한다.
--   단순히 'gift'가 들어간 리뷰는 "선물 받은 다른 제품", "gift me" 같은
--   오탐이 섞여 있어, 선물한 행동을 나타내는 표현만 LIKE로 잡는다.
-- ---------------------------------------------------------------------
WITH
-- 1. 리뷰 본문 소문자화 (변형 상품 제외)
base AS (
  SELECT product_name, category_leaf,
         discounted_price, actual_price, rating, rating_count,
         lower(review_content) AS txt
  FROM products
  WHERE is_variant_rep
),

-- 2. 선물한 행동을 나타내는 표현이 있는 상품만 선택
gift AS (
  SELECT product_name, category_leaf,
         discounted_price, actual_price, rating, rating_count, txt,
         -- 'gift' 단어가 몇 번 나오는지 (선물 언급 강도)
         (length(txt) - length(replace(txt, 'gift', ''))) // 4 AS gift_mentions
  FROM base
  WHERE (   txt LIKE '%i gifted%'      OR txt LIKE '%i have gifted%'
         OR txt LIKE '%gifted it%'     OR txt LIKE '%gifted this%'   OR txt LIKE '%gifted to%'
         OR txt LIKE '%as a gift%'     OR txt LIKE '%for gift%'
         OR txt LIKE '%a gift%'        OR txt LIKE '%great gift%'    OR txt LIKE '%good gift%'
         OR txt LIKE '%perfect gift%'  OR txt LIKE '%best gift%'
         OR txt LIKE '%gift for%'      OR txt LIKE '%gift to%'       OR txt LIKE '%to gift%'
         OR txt LIKE '%secret santa%')
    AND txt NOT LIKE '%received as a gift%'   -- 다른 제품을 선물 받았다는 언급 제외
),

-- 3. 받는 사람 태그 (리뷰에 등장하는 대상 단어 기준)
--    'skid'의 kid, 'childish'의 child처럼 다른 단어 속에 숨은 경우를 피하려고 앞뒤에 공백을 둔다
tagged AS (
  SELECT product_name, category_leaf, discounted_price, actual_price,
         rating, rating_count, gift_mentions,
         CASE
           WHEN txt LIKE '% kid%'   OR txt LIKE '% child %' OR txt LIKE '%children%'
             OR txt LIKE '% son %'  OR txt LIKE '%daughter%' OR txt LIKE '%baby%'      THEN '아이'
           WHEN txt LIKE '%mother%' OR txt LIKE '%father%'  OR txt LIKE '% mom%'
             OR txt LIKE '% dad%'   OR txt LIKE '%parent%'  OR txt LIKE '%mummy%'
             OR txt LIKE '%papa%'                                                      THEN '부모님'
           WHEN txt LIKE '%wife%'   OR txt LIKE '%husband%' OR txt LIKE '%girlfriend%'
             OR txt LIKE '%boyfriend%' OR txt LIKE '%friend%'
             OR txt LIKE '%brother%'   OR txt LIKE '%sister%'                          THEN '가족·친구'
           ELSE '누구에게나'
         END AS recipient
  FROM gift
),

-- 4. 품질 점수: 신뢰도 보정 평점 (리뷰가 적은 상품의 평점을 전체 평균 쪽으로 보정)
stats AS (
  SELECT AVG(rating) AS c, MEDIAN(rating_count) AS m FROM products
)

SELECT recipient                                   AS "받는사람",
       LEFT(product_name, 50)                      AS "추천상품",
       category_leaf                               AS "카테고리",
       discounted_price                            AS "할인가",
       actual_price                                AS "정가",
       rating,
       rating_count,
       gift_mentions                               AS "선물언급",
       ROUND((rating_count * rating + s.m * s.c) / (rating_count + s.m), 3) AS "보정평점"
FROM tagged
CROSS JOIN stats AS s
WHERE rating >= 4.0                                -- 선물은 실패하면 안 되므로 평점 4.0 이상만
ORDER BY CASE recipient WHEN '아이' THEN 1 WHEN '부모님' THEN 2
                        WHEN '가족·친구' THEN 3 ELSE 4 END,   -- 받는 사람별로 묶어서
         "보정평점" DESC;
