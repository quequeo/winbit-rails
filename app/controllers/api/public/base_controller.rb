module Api
  module Public
    class BaseController < ApplicationController
      include InvestorAuthentication
    end
  end
end
