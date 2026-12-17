class_name Projectile
extends RefCounted
## 날아가는 스킬 하나 (화염구, 유도탄). 호스트의 Sim만 가지고 있다.

var id: int
var owner: int                 ## 쏜 사람 (반사되면 반사한 사람으로 바뀐다)
var kind: int                  ## Tuning.Spell
var position: Vector2
var velocity: Vector2
var radius: float
var damage: float
var knockback: float
var life: float                ## 남은 시간 (초)
var homing_target := 0         ## 유도탄이 쫓는 플레이어
var turn_rate := 0.0           ## 유도탄 회전 속도 (라디안/초)
var dead := false
var blast := false             ## 폭발 화염구 증강: 맞거나 사라질 때 주변 폭발
var pierce := false            ## 관통 화염구 증강: 사람을 뚫고 지나간다
var hit_ids: Array[int] = []   ## 관통: 이미 맞힌 사람 (두 번 안 맞게)
var curve := false             ## 휘는 화염구 증강: 적 쪽으로 살짝 휜다
var snowball := false          ## 눈덩이 화염구 증강: 멀리 갈수록 커지고 세진다
var base_radius := 0.0
var base_knock := 0.0
var max_life := 1.0
var split := false             ## 분열 화염구: 맞거나 끝나면 4개로
var child := false             ## 쪼개진 작은 화염구 (다시 안 쪼개진다)
var boomerang := false         ## 부메랑 화염구
var returned := false
var ice := false               ## 얼음 화염구
var bomb := false              ## [Q] 튕튕 폭탄: 사람을 통과하며 튕기다가 끝에서 크게 펑
var grav := false              ## [Q] 중력장 구슬: 끝나거나 맞으면 중력장
