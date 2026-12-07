{
  flake.homeModules.colors = { config, lib, pkgs, ... }:
    let
      simpleThemes = {
        oxocarbon = {
          vim = "oxocarbon";
          ghostty = "oxocarbon";
          background = "dark";
        };
        ayu-light = {
          vim = "ayu";
          background = "light";
          ghostty = "Ayu Light";
        };
        ayu-dark = {
          vim = "ayu";
          background = "dark";
          ghostty = "Ayu";
        };
        everforest = {
          vim = "everforest";
          ghostty = "Everforest Dark Hard";
          background = "dark";
          extraSettings = {
            programs.nixvim.colorschemes.everforest.settings.background = "hard";
          };
        };
        hotblue = {
          vim-colorscheme = "blue";
          background = "dark";
          ghostty = "Hot Dog Stand";
        };
        github = {
          vim = "github-theme";
          vim-colorscheme = "github_light_default";
          background = "light";
          ghostty = "GitHub";
        };
        kanagawa = {
          vim = "kanagawa";
          vim-colorscheme = "kanagawa-dragon";
          background = "dark";
          ghostty = "Kanagawa Dragon";
        };
        gruvbox-light = {
          vim = "gruvbox";
          background = "light";
          ghostty = "Gruvbox Light";
        };
        gruvbox-dark = {
          vim = "gruvbox";
          background = "dark";
          ghostty = "Gruvbox Dark";
        };
        catppuccin = {
          vim = "catppuccin";
          vim-colorscheme = "catppuccin-mocha";
          background = "dark";
          ghostty = "Catppuccin Mocha";
        };
        tokyonight = {
          vim = "tokyonight";
          vim-colorscheme = "tokyonight-night";
          background = "dark";
          ghostty = "TokyoNight Night";
        };
        rose-pine = {
          vim = "rose-pine";
          background = "dark";
          ghostty = "Rose Pine";
        };
        nord = {
          vim = "nord";
          background = "dark";
          ghostty = "Nord";
        };
        catppuccin-latte = {
          vim = "catppuccin";
          vim-colorscheme = "catppuccin-latte";
          background = "light";
          ghostty = "Catppuccin Latte";
        };
        rose-pine-dawn = {
          vim = "rose-pine";
          vim-colorscheme = "rose-pine-dawn";
          background = "light";
          ghostty = "Rose Pine Dawn";
        };
        tokyonight-day = {
          vim = "tokyonight";
          vim-colorscheme = "tokyonight-day";
          background = "light";
          ghostty = "TokyoNight Day";
        };
        everforest-light = {
          vim = "everforest";
          ghostty = "Everforest Light Med";
          background = "light";
        };
        github-light-high-contrast = {
          vim = "github-theme";
          vim-colorscheme = "github_light_high_contrast";
          background = "light";
          ghostty = "GitHub Light High Contrast";
        };
        kanagawa-lotus = {
          vim = "kanagawa";
          vim-colorscheme = "kanagawa-lotus";
          background = "light";
          ghostty = "Kanagawa Lotus";
        };
        dayfox = {
          vim = "nightfox";
          vim-colorscheme = "dayfox";
          background = "light";
          ghostty = "Dayfox";
        };
        dawnfox = {
          vim = "nightfox";
          vim-colorscheme = "dawnfox";
          background = "light";
          ghostty = "Dawnfox";
        };
        melange-light = {
          vim = "melange";
          background = "light";
          ghostty = "Melange Light";
        };
        modus-operandi = {
          vim = "modus";
          background = "light";
          ghostty = "Modus Operandi";
        };
        gruvbox-material-light = {
          vim = "gruvbox-material";
          background = "light";
          ghostty = "Gruvbox Material Light";
        };
        nord-light = {
          vim = "nord";
          background = "light";
          ghostty = "Nord Light";
        };
        github-light = {
          vim = "github-theme";
          vim-colorscheme = "github_light_default";
          background = "light";
          ghostty = "GitHub Light Default";
        };
        gruvbox-light-hard = {
          vim = "gruvbox";
          background = "light";
          ghostty = "Gruvbox Light Hard";
          extraSettings = {
            programs.nixvim.colorschemes.gruvbox.settings.contrast = "hard";
          };
        };
        modus-operandi-tinted = {
          vim = "modus";
          background = "light";
          ghostty = "Modus Operandi Tinted";
          extraSettings = {
            programs.nixvim.colorschemes.modus.settings.variants.modus_operandi = "tinted";
          };
        };
        zenbones = {
          vim-plugins = [ "zenbones-nvim" "lush-nvim" ];
          vim-colorscheme = "zenbones";
          background = "light";
          ghostty = "Zenbones Light";
        };
        seoulbones = {
          vim-plugins = [ "zenbones-nvim" "lush-nvim" ];
          vim-colorscheme = "seoulbones";
          background = "light";
          ghostty = "Seoulbones Light";
        };
        neobones = {
          vim-plugins = [ "zenbones-nvim" "lush-nvim" ];
          vim-colorscheme = "neobones";
          background = "light";
          ghostty = "Neobones Light";
        };
        kanso-pearl = {
          vim-plugins = [ "kanso-nvim" ];
          vim-colorscheme = "kanso-pearl";
          background = "light";
          ghostty = "Kanso Pearl";
        };
        alabaster = {
          vim-plugins = [ "alabaster-nvim" ];
          vim-colorscheme = "alabaster";
          background = "light";
          ghostty = "Alabaster";
        };
        # https://github.com/sheaf/groovy-lambda
        groovy-lambda = groovyLambda "dark" "Gruvbox Material Dark" {
          fg = "#D4BFA0";
          comment = "#7E6B5F";
          punctuation = "#D4BE98";
          operator = "#A3D349";
          constant = "#CCA143";
          literal = "#97A2A7";
          escape = "#CCC370";
          keyword = "#CC524B";
          type = "#6B95C5";
          variable = "#82AED8";
          module = "#73A36C";
          function = "#66A89D";
          preproc = "#9B84DA";
          label = "#8BBBC2";
          tyapp = "#B3DDF5";
        };
        groovy-lambda-light = groovyLambda "light" "Gruvbox Material Light" {
          fg = "#654735";
          comment = "#928374";
          punctuation = "#654735";
          operator = "#5F6A28";
          constant = "#946000";
          literal = "#5C6A72";
          escape = "#7F6600";
          keyword = "#B23C3C";
          type = "#3A6596";
          variable = "#41709E";
          module = "#46723A";
          function = "#2F7569";
          preproc = "#7558B0";
          label = "#2F7680";
          tyapp = "#2B6F9E";
        };
      };

      groovyLambda = background: ghostty: palette: {
        vim = "gruvbox-material";
        inherit background ghostty;
        extraSettings.programs.nixvim = {
          colorschemes.gruvbox-material.settings = {
            foreground = "material";
            background = "medium";
          };
          highlightOverride = groovyLambdaHighlights palette;
          extraFiles."queries/haskell/highlights.scm".text = ''
            ;; extends

            ["::" "->" "=>" "=" "|" "<-" "\\" ".." "."] @keyword.operator

            (module "." @module)

            (as "@" @operator.as_pattern)

            (type_application "@" @operator.type_application)

            [
              (type/variable)
              (type_params (variable))
              (quantified_variables (variable))
            ] @type.parameter

            (label) @label
          '';
        };
      };

      groovyLambdaHighlights = { fg, comment, punctuation, operator, constant, literal, escape, keyword, type, variable, module, function, preproc, label, tyapp }:
        let
          groups = colour: style: names: lib.genAttrs names (_: { fg = colour; } // style);
        in lib.mergeAttrsList [
          (groups comment {} [ "Comment" "@comment" "@comment.documentation" ])
          (groups punctuation {} [ "Delimiter" "@punctuation.bracket" "@punctuation.delimiter" ])
          (groups operator {} [ "Operator" "@operator" ])
          (groups constant {} [ "Constant" "@constant" "@constructor" "@variable.member" "@operator.as_pattern" ])
          (groups literal {} [ "String" "Character" "Number" "Float" "Boolean" "@string" "@character" "@number" "@number.float" "@boolean" ])
          (groups escape {} [ "SpecialChar" "@string.escape" ])
          (groups keyword {} [ "Keyword" "Statement" "Conditional" "Repeat" "Include" "@keyword" "@keyword.conditional" "@keyword.import" "@keyword.repeat" "@keyword.exception" "@keyword.return" "@keyword.function" ])
          (groups keyword { bold = true; } [ "@keyword.operator" ])
          (groups keyword { italic = true; } [ "@keyword.repeat.haskell" ])
          (groups type {} [ "Type" "@type" "@type.builtin" ])
          (groups variable { italic = true; } [ "@type.parameter" ])
          (groups module {} [ "@module" ])
          (groups function {} [ "Function" "@function" "@function.call" "@function.method" ])
          (groups fg {} [ "@variable.haskell" "@variable.parameter.haskell" "@function.call.haskell" ])
          (groups preproc { bold = true; } [ "PreProc" "@keyword.directive" ])
          (groups label {} [ "@label" ])
          (groups tyapp {} [ "@operator.type_application" ])
        ];

      theme = themeName: themeConf:
        let base = {
              programs.ghostty.settings.theme = themeConf.ghostty;
              programs.nixvim.opts.background = themeConf.background; # "light" or "dark"
            };
            vim1 = if themeConf ? vim then {
              programs.nixvim.colorschemes.${themeConf.vim}.enable = true;
            } else {};
            vim2 = if themeConf ? vim-colorscheme then {
              programs.nixvim.colorscheme = themeConf.vim-colorscheme;
            } else {};
            vim3 = if themeConf ? vim-plugins then {
              programs.nixvim.extraPlugins = map (p: pkgs.vimPlugins.${p}) themeConf.vim-plugins;
            } else {};
            extra = if themeConf ? extraSettings then themeConf.extraSettings else {};
        in lib.mkIf (config.style.colors.theme == themeName)
             (lib.foldl' lib.recursiveUpdate base [ vim1 vim2 vim3 extra ]);
    in
    {

      options.style.colors.theme = lib.mkOption {
        type = lib.types.enum (lib.attrNames simpleThemes);
        description = "Color theme name";
      };

      options.style.colors.background = lib.mkOption {
        type = lib.types.enum [ "light" "dark" ];
        readOnly = true;
        description = "Whether the selected theme has a light or dark background. Derived from the theme.";
      };

      config = lib.mkMerge (
        lib.attrValues (lib.mapAttrs theme simpleThemes) ++
        [
          { style.colors.background = simpleThemes.${config.style.colors.theme}.background; }
        ]
        );
    };
}
