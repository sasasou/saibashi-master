function sec = interpolate_wing_section(af_root, af_tip, chord_root, chord_tip, eta, x_grid)
% INTERPOLATE_WING_SECTION 翼根・翼端の翼型とコード長から任意スパン位置の翼断面を線形補間する
%
%   sec = interpolate_wing_section(af_root, af_tip, chord_root, chord_tip, eta)
%   sec = interpolate_wing_section(af_root, af_tip, chord_root, chord_tip, eta, x_grid)
%
% 入力:
%   af_root, af_tip       : load_airfoil_dat で読み込んだ翼根・翼端の翼型構造体
%   chord_root, chord_tip : 翼根・翼端の翼弦長（コード長） [mm]
%   eta                   : 区間内の無次元スパン位置 [0 = 翼根, 1 = 翼端]
%   x_grid                : 無次元弦位置配列 [0..1]（省略時はコサイン分布 201点）
%
% 出力構造体 sec:
%   sec.eta      : 無次元スパン位置
%   sec.chord    : 補間後の翼弦長 [mm]
%   sec.x_norm   : 無次元弦位置 [0..1]
%   sec.zu_norm  : 補間後の上面無次元座標 z_u / c
%   sec.zl_norm  : 補間後の下面無次元座標 z_l / c
%   sec.X        : 実寸弦位置 [mm] (0 .. chord)
%   sec.Z_upper  : 実寸上面高さ [mm]
%   sec.Z_lower  : 実寸下面高さ [mm]

    if nargin < 6 || isempty(x_grid)
        % 前縁・後縁付近を細かく取れるコサイン分布
        beta   = linspace(0, pi, 201);
        x_grid = 0.5 * (1 - cos(beta));
    end
    x_grid = x_grid(:).';

    validateattributes(eta,        {'numeric'}, {'scalar', '>=', -1e-9, '<=', 1 + 1e-9});
    validateattributes(chord_root, {'numeric'}, {'scalar', 'positive'});
    validateattributes(chord_tip,  {'numeric'}, {'scalar', 'positive'});

    eta = min(1, max(0, eta));

    % コード長の線形補間
    chord = (1 - eta) * chord_root + eta * chord_tip;

    % 翼根・翼端の上下面を共通の無次元 x_grid 上へ補間し、スパン方向に線形補間
    zu_root = interp1(af_root.x_u, af_root.z_u, x_grid, 'pchip', 'extrap');
    zl_root = interp1(af_root.x_l, af_root.z_l, x_grid, 'pchip', 'extrap');
    zu_tip  = interp1(af_tip.x_u,  af_tip.z_u,  x_grid, 'pchip', 'extrap');
    zl_tip  = interp1(af_tip.x_l,  af_tip.z_l,  x_grid, 'pchip', 'extrap');

    zu_norm = (1 - eta) * zu_root + eta * zu_tip;
    zl_norm = (1 - eta) * zl_root + eta * zl_tip;

    sec = struct();
    sec.eta      = eta;
    sec.chord    = chord;
    sec.x_norm   = x_grid;
    sec.zu_norm  = zu_norm;
    sec.zl_norm  = zl_norm;
    sec.X        = chord * x_grid;
    sec.Z_upper  = chord * zu_norm;
    sec.Z_lower  = chord * zl_norm;
end
