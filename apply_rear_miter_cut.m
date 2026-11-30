function [res_top_out, res_bot_out, miter_info] = apply_rear_miter_cut(res_top, res_bot, miter_gap_mm)
% APPLY_REAR_MITER_CUT リアスパー側で干渉する上下菜箸の双方を角の二等分面で均等に削る
%
%   [res_top_out, res_bot_out, miter_info] = apply_rear_miter_cut(res_top, res_bot, miter_gap_mm)
%
% 原理:
%   同一平面（XZ面）内でリアスパー側へ向かって収束する上下2本の同径円筒（菜箸）が
%   干渉するとき、双方の中心軸から等距離にある角の二等分面 Π_bisect 上で双方を
%   カット（留め切り／マイターカット）することで、3次元空間の全点で干渉を完全に除去する。
%   - 上側菜箸のリアスパー側端面: w_rear(phi) = min(w_rear_spar(phi), w_miter_top(phi))
%   - 下側菜箸のリアスパー側端面: w_rear(phi) = min(w_rear_spar(phi), w_miter_bot(phi))
%   ※ 外周面同士の接触を防ぐため、二等分面交点は外半径 r_out を用いて計算する。
%
% 入力:
%   res_top, res_bot : 上側・下側菜箸の compute_saibashi_intersection 結果構造体
%   miter_gap_mm     : 双方の突き合わせ面に設ける隙間 [mm]（ピタッと突き合わせるなら 0, 既定 0）
%
% 出力:
%   res_top_out, res_bot_out : 削り込み反映後の結果構造体（X_rear_3d, L_total_min 等も再計算済み）
%   miter_info               : マイターカット情報構造体

    if nargin < 3 || isempty(miter_gap_mm)
        miter_gap_mm = 0.0;
    end

    res_top_out = res_top;
    res_bot_out = res_bot;

    miter_info = struct();
    miter_info.applied      = false;
    miter_info.trim_top_mm  = 0.0;
    miter_info.trim_bot_mm  = 0.0;
    miter_info.gap_mm       = miter_gap_mm;
    miter_info.O_int        = [NaN; NaN];
    miter_info.m_vec        = [NaN; NaN];
    miter_info.u_mid        = [NaN; NaN];
    miter_info.invalid_cut  = false;

    % 各菜箸の中心軸（XZ面内）: Q1 + w * t_vec
    Qt = [res_top.frame.Q1(1); res_top.frame.Q1(3)];
    tt = [res_top.frame.e_w(1); res_top.frame.e_w(3)];
    nt = [res_top.frame.e_u(1); res_top.frame.e_u(3)];

    Qb = [res_bot.frame.Q1(1); res_bot.frame.Q1(3)];
    tb = [res_bot.frame.e_w(1); res_bot.frame.e_w(3)];
    nb = [res_bot.frame.e_u(1); res_bot.frame.e_u(3)];

    % 2本の中心軸の交点 O_int: Qt + s_t * tt = Qb + s_b * tb
    M_sys = [tt, -tb];
    det_M = tt(1)*(-tb(2)) - tt(2)*(-tb(1)); % = tb_x*tt_z - tt_x*tb_z
    if abs(det_M) < 1e-8
        % 2本がほぼ平行（交差しない）場合はマイターカット不要
        res_top_out.miter_cut = make_item_miter_struct(false, 0, miter_info);
        res_bot_out.miter_cut = make_item_miter_struct(false, 0, miter_info);
        return;
    end

    s_sol = M_sys \ (Qb - Qt);
    O_int = Qt + s_sol(1) * tt;

    % 角の二等分線方向 u_mid（主桁 -> リアスパー方向）と上向き単位法線 m_vec
    u_mid = tt + tb;
    if norm(u_mid) < 1e-9
        res_top_out.miter_cut = make_item_miter_struct(false, 0, miter_info);
        res_bot_out.miter_cut = make_item_miter_struct(false, 0, miter_info);
        return;
    end
    u_mid = u_mid / norm(u_mid);
    m_vec = [-u_mid(2); u_mid(1)]; % +X に対して +90deg 回転（上向き）
    if dot(m_vec, nt) < 0
        m_vec = -m_vec;
    end

    % 上側菜箸はリアスパーへ向かって二等分面へ近づく（dot(tt, m_vec) < 0）、
    % 下側菜箸は二等分面へ近づく（dot(tb, m_vec) > 0）ことを確認
    denom_t = dot(tt, m_vec);
    denom_b = dot(tb, m_vec);
    if denom_t >= -1e-9 || denom_b <= 1e-9
        % リアスパー側に向かって発散する配置（干渉しない）
        res_top_out.miter_cut = make_item_miter_struct(false, 0, miter_info);
        res_bot_out.miter_cut = make_item_miter_struct(false, 0, miter_info);
        return;
    end

    miter_info.O_int = O_int;
    miter_info.m_vec = m_vec;
    miter_info.u_mid = u_mid;

    % --- 上側・下側それぞれの二等分面交点 w_miter(phi) を計算（外半径 r_out 基準） ---
    half_g = 0.5 * miter_gap_mm;

    % 上側: (Qt - O_int + r_out*cos(phi)*nt) . m + w * denom_t = +half_g
    phi_t = res_top.phi;
    num_t = half_g - (dot(Qt - O_int, m_vec) + res_top.r_out * cos(phi_t) * dot(nt, m_vec));
    w_miter_t = num_t / denom_t;

    % 下側: (Qb - O_int + r_out*cos(phi)*nb) . m + w * denom_b = -half_g
    phi_b = res_bot.phi;
    num_b = -half_g - (dot(Qb - O_int, m_vec) + res_bot.r_out * cos(phi_b) * dot(nb, m_vec));
    w_miter_b = num_b / denom_b;

    % リアスパー相貫端 w_rear より手前に二等分面が来る箇所だけ削る
    trim_t = max(0, res_top.w_rear - w_miter_t);
    trim_b = max(0, res_bot.w_rear - w_miter_b);

    max_trim_t = max(trim_t);
    max_trim_b = max(trim_b);

    if max_trim_t <= 1e-4 && max_trim_b <= 1e-4
        % 干渉なし（削り不要）
        res_top_out.miter_cut = make_item_miter_struct(false, 0, miter_info);
        res_bot_out.miter_cut = make_item_miter_struct(false, 0, miter_info);
        return;
    end

    % --- 削り込みを適用し、3D座標および主要寸法を再計算 ---
    w_rear_t_new = min(res_top.w_rear, w_miter_t);
    w_rear_b_new = min(res_bot.w_rear, w_miter_b);

    miter_info.applied     = true;
    miter_info.trim_top_mm = max_trim_t;
    miter_info.trim_bot_mm = max_trim_b;
    miter_info.invalid_cut = any(w_rear_t_new <= res_top.w_main + 1.0) || ...
                             any(w_rear_b_new <= res_bot.w_main + 1.0);

    res_top_out = rebuild_with_new_w_rear(res_top, w_rear_t_new, make_item_miter_struct(max_trim_t > 1e-4, max_trim_t, miter_info));
    res_bot_out = rebuild_with_new_w_rear(res_bot, w_rear_b_new, make_item_miter_struct(max_trim_b > 1e-4, max_trim_b, miter_info));
end

%% ===== w_rear 更新後の 3D座標・主要寸法の再計算 =====
function res_out = rebuild_with_new_w_rear(res_in, w_rear_new, item_miter)
    res_out = res_in;
    res_out.w_rear_spar = res_in.w_rear; % 元のリアスパー相貫曲線を保持
    res_out.w_rear      = w_rear_new;

    f = res_in.frame;
    N = numel(res_in.phi);
    X_rear_3d = zeros(3, N);
    for i = 1:N
        % マイターカット部は外周面 r_out との交線だが、描画・検証整合のため r_calc を基本に生成
        radial = res_in.r_calc * (cos(res_in.phi(i)) * f.e_u + sin(res_in.phi(i)) * f.e_v);
        X_rear_3d(:, i) = f.Q1 + radial + w_rear_new(i) * f.e_w;
    end
    res_out.X_rear_3d = X_rear_3d;

    res_out.w_rear_min  = min(w_rear_new);
    res_out.w_rear_max  = max(w_rear_new);
    res_out.w_rear_ref  = interp1(res_in.phi, w_rear_new, 0, 'linear');
    res_out.L_total_max = res_out.w_rear_max - res_out.w_main_min;
    res_out.L_total_min = res_out.w_rear_min - res_out.w_main_max;
    res_out.L_ref       = res_out.w_rear_ref - res_out.w_main_ref;
    res_out.depth_rear  = res_out.w_rear_max - res_out.w_rear_min;
    res_out.miter_cut   = item_miter;

    if any(w_rear_new <= res_in.w_main)
        res_out.warnings{end+1} = 'リアスパー側干渉削り込みが主桁側カットラインに達しています。菜箸径を見直してください。';
    end
end

function s = make_item_miter_struct(applied, trim_mm, info)
    s = struct();
    s.applied = applied;
    s.trim_mm = trim_mm;
    s.gap_mm  = info.gap_mm;
    s.O_int   = info.O_int;
    s.m_vec   = info.m_vec;
    s.u_mid   = info.u_mid;
end
